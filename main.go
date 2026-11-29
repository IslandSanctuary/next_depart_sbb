package main

import (
	"encoding/json"
	"errors"
	"flag"
	"fmt"
	"net/http"
	"net/url"
	"os"
	"strconv"
	"strings"
	"time"
)

const (
	stationboardURL = "https://transport.opendata.ch/v1/stationboard"
	locationsURL    = "https://transport.opendata.ch/v1/locations"
	timeLayout      = "2006-01-02T15:04:05-0700"
	limit           = 5

	defaultRefresh = 60 * time.Second
)

var httpClient = &http.Client{Timeout: 15 * time.Second}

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

func main() {
	if err := run(os.Args[1:]); err != nil {
		if errors.Is(err, flag.ErrHelp) {
			return
		}
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run(args []string) error {
	flags := flag.NewFlagSet("next_depart_sbb", flag.ContinueOnError)
	refresh := flags.Duration("refresh", defaultRefresh, "refresh interval for the TUI")
	flags.Usage = func() {
		fmt.Fprintf(flags.Output(), "Usage: %s [-refresh duration] [once [station...]]\n\n", flags.Name())
		fmt.Fprintln(flags.Output(), "Without a subcommand the interactive departure board starts when stdin is a terminal; otherwise the one-shot mode runs.")
		fmt.Fprintln(flags.Output(), "\nFlags:")
		flags.PrintDefaults()
	}
	if err := flags.Parse(args); err != nil {
		return err
	}

	rest := flags.Args()
	if len(rest) > 0 {
		switch rest[0] {
		case "once":
			return runOnce(rest[1:])
		default:
			return fmt.Errorf("unknown command %q (expected \"once\")", rest[0])
		}
	}

	if !stdinIsTerminal() {
		return runOnce(nil)
	}

	// The interactive TUI arrives in a later step; keep the one-shot flow for
	// bare terminal invocations until then.
	_ = refresh
	return runOnce(nil)
}

func stdinIsTerminal() bool {
	info, err := os.Stdin.Stat()
	return err == nil && info.Mode()&os.ModeCharDevice != 0
}

func fetchStations(query string) ([]stationMatch, error) {
	u, err := url.Parse(locationsURL)
	if err != nil {
		return nil, fmt.Errorf("building request URL: %w", err)
	}

	queryValues := u.Query()
	queryValues.Set("query", query)
	queryValues.Set("type", "station")
	u.RawQuery = queryValues.Encode()

	var response locationsResponse
	if err := getJSON(u.String(), &response); err != nil {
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

func fetchDepartures(station stationMatch) ([]departure, error) {
	u, err := url.Parse(stationboardURL)
	if err != nil {
		return nil, fmt.Errorf("building request URL: %w", err)
	}

	query := u.Query()
	query.Set("station", station.ID)
	query.Set("limit", strconv.Itoa(limit))
	u.RawQuery = query.Encode()

	var board stationboardResponse
	if err := getJSON(u.String(), &board); err != nil {
		return nil, fmt.Errorf("fetching departures: %w", err)
	}
	return board.Stationboard, nil
}

func getJSON(rawURL string, target any) error {
	resp, err := httpClient.Get(rawURL)
	if err != nil {
		return err
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return fmt.Errorf("unexpected HTTP status %s", resp.Status)
	}
	return json.NewDecoder(resp.Body).Decode(target)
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
	if trimmed := strings.TrimLeft(number, "0"); trimmed != "" {
		number = trimmed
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

func countdown(dep time.Time) string {
	remaining := time.Until(dep)
	if remaining < 0 {
		return "🚆"
	}
	return fmt.Sprintf("%d'", int(remaining.Minutes()))
}
