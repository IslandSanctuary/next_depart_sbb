package main

import (
	"bufio"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/http"
	"net/url"
	"os"
	"strconv"
	"strings"
	"time"
)

const (
	stationboardURL = "https://transport.opendata.ch/v1/stationboard"
	timeLayout      = "2006-01-02T15:04:05-0700"
	limit           = 5
)

type stationboardResponse struct {
	Stationboard []departure `json:"stationboard"`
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
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run() error {
	fmt.Print("Station: ")
	station, err := readStation(os.Stdin)
	if err != nil {
		return err
	}
	if !stdinIsTerminal() {
		fmt.Println()
	}

	departures, err := fetchDepartures(station)
	if err != nil {
		return err
	}
	if len(departures) == 0 {
		return fmt.Errorf("No departures found for %q", station)
	}
	if len(departures) > limit {
		departures = departures[:limit]
	}

	if printed := printDepartures(departures); printed == 0 {
		return fmt.Errorf("No departures found for %q", station)
	}
	return nil
}

func stdinIsTerminal() bool {
	info, err := os.Stdin.Stat()
	return err == nil && info.Mode()&os.ModeCharDevice != 0
}

func readStation(r io.Reader) (string, error) {
	scanner := bufio.NewScanner(r)
	if !scanner.Scan() {
		if err := scanner.Err(); err != nil {
			return "", fmt.Errorf("reading station: %w", err)
		}
		return "", errors.New("no station name provided")
	}

	station := strings.TrimSpace(scanner.Text())
	if station == "" {
		return "", errors.New("no station name provided")
	}
	return station, nil
}

func fetchDepartures(station string) ([]departure, error) {
	u, err := url.Parse(stationboardURL)
	if err != nil {
		return nil, fmt.Errorf("building request URL: %w", err)
	}

	query := u.Query()
	query.Set("station", station)
	query.Set("limit", strconv.Itoa(limit))
	u.RawQuery = query.Encode()

	client := &http.Client{Timeout: 15 * time.Second}
	resp, err := client.Get(u.String())
	if err != nil {
		return nil, fmt.Errorf("fetching departures: %w", err)
	}
	defer resp.Body.Close()

	if resp.StatusCode != http.StatusOK {
		return nil, fmt.Errorf("fetching departures: unexpected HTTP status %s", resp.Status)
	}

	var board stationboardResponse
	if err := json.NewDecoder(resp.Body).Decode(&board); err != nil {
		return nil, fmt.Errorf("decoding stationboard: %w", err)
	}
	return board.Stationboard, nil
}

func printDepartures(departures []departure) int {
	printed := 0
	for _, d := range departures {
		dep, ok := departureTime(d)
		if !ok {
			continue
		}

		remaining := time.Until(dep)
		countdown := fmt.Sprintf("%d'", int(remaining.Minutes()))
		if remaining < 0 {
			countdown = "🚆"
		}
		fmt.Printf("%s %s %s\n", lineLabel(d), d.To, countdown)
		printed++
	}
	return printed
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
