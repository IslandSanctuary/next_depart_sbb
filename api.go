package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
)

const (
	defaultLocationsURL    = "https://transport.opendata.ch/v1/locations"
	defaultStationboardURL = "https://transport.opendata.ch/v1/stationboard"
	timeLayout             = "2006-01-02T15:04:05-0700"
	limit                  = 5

	requestTimeout = 15 * time.Second
	maxAttempts    = 3
)

var (
	locationsURL    = defaultLocationsURL
	stationboardURL = defaultStationboardURL

	httpClient     = &http.Client{Timeout: requestTimeout}
	retryBaseDelay = 500 * time.Millisecond
)

type stationboardResponse struct {
	Stationboard []departure `json:"stationboard"`
}

type locationsResponse struct {
	Stations []stationMatch `json:"stations"`
}

type stationMatch struct {
	ID   string `json:"id"`
	Name string `json:"name"`
}

type departure struct {
	Name     string `json:"name"`
	Category string `json:"category"`
	Number   string `json:"number"`
	To       string `json:"to"`
	Stop     stop   `json:"stop"`
}

type stop struct {
	Departure          string     `json:"departure"`
	DepartureTimestamp *int64     `json:"departureTimestamp"`
	Prognosis          *prognosis `json:"prognosis"`
}

type prognosis struct {
	Departure string `json:"departure"`
}

// boardResult is one station's outcome from a concurrent board refresh.
type boardResult struct {
	Station    stationMatch
	Departures []departure
	Err        error
}

func fetchStations(ctx context.Context, query string) ([]stationMatch, error) {
	u, err := url.Parse(locationsURL)
	if err != nil {
		return nil, fmt.Errorf("building request URL: %w", err)
	}

	queryValues := u.Query()
	queryValues.Set("query", query)
	queryValues.Set("type", "station")
	u.RawQuery = queryValues.Encode()

	var response locationsResponse
	if err := fetchJSON(ctx, u.String(), &response); err != nil {
		return nil, fmt.Errorf("fetching stations: %w", err)
	}

	matches := make([]stationMatch, 0, len(response.Stations))
	for _, station := range response.Stations {
		if station.ID == "" || station.Name == "" {
			continue
		}
		matches = append(matches, station)
	}
	return matches, nil
}

func fetchDepartures(ctx context.Context, station stationMatch) ([]departure, error) {
	u, err := url.Parse(stationboardURL)
	if err != nil {
		return nil, fmt.Errorf("building request URL: %w", err)
	}

	query := u.Query()
	query.Set("station", station.ID)
	query.Set("limit", strconv.Itoa(limit))
	u.RawQuery = query.Encode()

	var board stationboardResponse
	if err := fetchJSON(ctx, u.String(), &board); err != nil {
		return nil, fmt.Errorf("fetching departures: %w", err)
	}
	return board.Stationboard, nil
}

// fetchAllBoards fetches every station concurrently and returns results in the
// same order as the input.
func fetchAllBoards(ctx context.Context, stations []stationMatch) []boardResult {
	results := make([]boardResult, len(stations))

	var wg sync.WaitGroup
	for i, station := range stations {
		wg.Add(1)
		go func(index int, station stationMatch) {
			defer wg.Done()
			departures, err := fetchDepartures(ctx, station)
			results[index] = boardResult{Station: station, Departures: departures, Err: err}
		}(i, station)
	}
	wg.Wait()

	return results
}

// fetchJSON performs a GET request with a 15 s timeout and up to three
// attempts. Network and 5xx errors are retried with 500 ms/1 s backoff;
// 4xx responses and malformed JSON fail immediately.
func fetchJSON(ctx context.Context, rawURL string, target any) error {
	// Leave room for every attempt plus the two backoff sleeps; the client and
	// each attempt also carry their own 15 s deadline.
	ctx, cancel := context.WithTimeout(ctx, maxAttempts*requestTimeout+5*time.Second)
	defer cancel()

	var lastErr error

	for attempt := 1; attempt <= maxAttempts; attempt++ {
		retryable, err := getJSON(ctx, rawURL, target)
		if err == nil {
			return nil
		}
		if ctxErr := ctx.Err(); ctxErr != nil {
			return ctxErr
		}
		if !retryable {
			return err
		}
		lastErr = err

		if attempt == maxAttempts {
			break
		}
		delay := retryBaseDelay * time.Duration(1<<(attempt-1))
		timer := time.NewTimer(delay)
		select {
		case <-ctx.Done():
			timer.Stop()
			return ctx.Err()
		case <-timer.C:
		}
	}

	return fmt.Errorf("after %d attempts: %w", maxAttempts, lastErr)
}

func getJSON(ctx context.Context, rawURL string, target any) (retryable bool, err error) {
	attemptCtx, cancel := context.WithTimeout(ctx, requestTimeout)
	defer cancel()

	req, err := http.NewRequestWithContext(attemptCtx, http.MethodGet, rawURL, nil)
	if err != nil {
		return false, fmt.Errorf("building request: %w", err)
	}

	resp, err := httpClient.Do(req)
	if err != nil {
		return true, err
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		_, _ = io.Copy(io.Discard, io.LimitReader(resp.Body, 1<<20))
		return resp.StatusCode >= 500, fmt.Errorf("unexpected HTTP status %s", resp.Status)
	}

	if err := json.NewDecoder(io.LimitReader(resp.Body, 1<<20)).Decode(target); err != nil {
		return false, fmt.Errorf("decoding response: %w", err)
	}
	return false, nil
}

type timedDeparture struct {
	departure
	dep time.Time
}

// timedDepartures keeps departures with a usable time and sorts them soonest
// first.
func timedDepartures(departures []departure) []timedDeparture {
	timed := make([]timedDeparture, 0, len(departures))
	for _, d := range departures {
		dep, ok := departureTime(d)
		if !ok {
			continue
		}
		timed = append(timed, timedDeparture{departure: d, dep: dep})
	}

	sort.SliceStable(timed, func(i, j int) bool {
		return timed[i].dep.Before(timed[j].dep)
	})
	return timed
}

// departureTime prefers real-time data, then the scheduled timestamp.
func departureTime(d departure) (time.Time, bool) {
	if d.Stop.Prognosis != nil && d.Stop.Prognosis.Departure != "" {
		if t, err := time.Parse(timeLayout, d.Stop.Prognosis.Departure); err == nil {
			return t, true
		}
	}

	if d.Stop.DepartureTimestamp != nil {
		return time.Unix(*d.Stop.DepartureTimestamp, 0), true
	}

	if d.Stop.Departure != "" {
		if t, err := time.Parse(timeLayout, d.Stop.Departure); err == nil {
			return t, true
		}
	}
	return time.Time{}, false
}

// lineLabel renders the line number the way a departure board would, e.g. "10"
// for a tram or "S3" for an S-Bahn.
func lineLabel(d departure) string {
	number := strings.TrimSpace(d.Number)
	if number != "" {
		number = strings.TrimLeft(number, "0")
	}
	category := strings.TrimSpace(d.Category)

	switch {
	case number == "" && category == "":
		return d.Name
	case number == "":
		return category
	case category == "" || category == "T" || category == "B":
		return number
	default:
		return category + number
	}
}

var swissLocation = func() *time.Location {
	location, err := time.LoadLocation("Europe/Zurich")
	if err != nil {
		return time.Local
	}
	return location
}()

// departureClock renders the scheduled clock time in Swiss local time,
// regardless of the machine's timezone.
func departureClock(dep time.Time) string {
	return dep.In(swissLocation).Format("15:04")
}

func countdown(dep time.Time) string {
	remaining := time.Until(dep)
	if remaining < 0 {
		return "🚆"
	}
	return fmt.Sprintf("%d'", int(remaining.Minutes()))
}
