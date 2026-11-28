package main

import (
	"bufio"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"net/url"
	"os"
	"sort"
	"strconv"
	"strings"
	"time"
)

const (
	stationboardURL = "https://transport.opendata.ch/v1/stationboard"
	locationsURL    = "https://transport.opendata.ch/v1/locations"
	timeLayout      = "2006-01-02T15:04:05-0700"
	limit           = 5
)

var (
	errNoInput = errors.New("no input provided")
	httpClient = &http.Client{Timeout: 15 * time.Second}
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

func main() {
	if err := run(); err != nil {
		fmt.Fprintln(os.Stderr, err)
		os.Exit(1)
	}
}

func run() error {
	scanner := bufio.NewScanner(os.Stdin)

	station, err := selectStation(scanner)
	if err != nil {
		return err
	}

	departures, err := fetchDepartures(station)
	if err != nil {
		return err
	}
	if len(departures) == 0 {
		return fmt.Errorf("No departures found for %q", station.Name)
	}
	if len(departures) > limit {
		departures = departures[:limit]
	}

	if printed := printDepartures(departures); printed == 0 {
		return fmt.Errorf("No departures found for %q", station.Name)
	}
	return nil
}

func stdinIsTerminal() bool {
	info, err := os.Stdin.Stat()
	return err == nil && info.Mode()&os.ModeCharDevice != 0
}

func selectStation(scanner *bufio.Scanner) (stationMatch, error) {
	for {
		query, err := readStation(scanner)
		if err != nil {
			return stationMatch{}, err
		}

		matches, err := fetchStations(query)
		if err != nil {
			return stationMatch{}, err
		}
		if len(matches) == 0 {
			return stationMatch{}, fmt.Errorf("No stations found for %q", query)
		}

		if len(matches) == 1 {
			confirmed, err := confirmStation(scanner, matches[0])
			if err != nil {
				return stationMatch{}, err
			}
			if confirmed {
				return matches[0], nil
			}
			continue
		}

		return pickStation(scanner, matches)
	}
}

func confirmStation(scanner *bufio.Scanner, station stationMatch) (bool, error) {
	fmt.Printf("Found: %s\n", station.Name)

	for {
		answer, err := readLine(scanner, "Use this station? [Y/n]: ")
		if err != nil {
			if errors.Is(err, errNoInput) {
				return false, errors.New("no confirmation provided")
			}
			return false, fmt.Errorf("reading confirmation: %w", err)
		}

		switch strings.ToLower(answer) {
		case "", "y", "yes":
			return true, nil
		case "n", "no":
			return false, nil
		default:
			fmt.Println("Please answer y or n.")
		}
	}
}

func pickStation(scanner *bufio.Scanner, stations []stationMatch) (stationMatch, error) {
	fmt.Println("Multiple stations found:")
	for i, station := range stations {
		fmt.Printf("  %d) %s\n", i+1, station.Name)
	}

	for {
		answer, err := readLine(scanner, fmt.Sprintf("Choose station [1-%d]: ", len(stations)))
		if err != nil {
			if errors.Is(err, errNoInput) {
				return stationMatch{}, errors.New("no station selected")
			}
			return stationMatch{}, fmt.Errorf("reading station choice: %w", err)
		}

		choice, err := strconv.Atoi(answer)
		if err == nil && choice >= 1 && choice <= len(stations) {
			return stations[choice-1], nil
		}
		fmt.Printf("Please enter a number between 1 and %d.\n", len(stations))
	}
}

func readStation(scanner *bufio.Scanner) (string, error) {
	station, err := readLine(scanner, "Station: ")
	if err != nil {
		if errors.Is(err, errNoInput) {
			return "", errors.New("no station name provided")
		}
		return "", fmt.Errorf("reading station: %w", err)
	}
	if station == "" {
		return "", errors.New("no station name provided")
	}
	return station, nil
}

func readLine(scanner *bufio.Scanner, prompt string) (string, error) {
	fmt.Print(prompt)
	if !scanner.Scan() {
		if err := scanner.Err(); err != nil {
			return "", err
		}
		return "", errNoInput
	}
	if !stdinIsTerminal() {
		fmt.Println()
	}
	return strings.TrimSpace(scanner.Text()), nil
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

func printDepartures(departures []departure) int {
	type timedDeparture struct {
		departure
		dep time.Time
	}

	timed := make([]timedDeparture, 0, len(departures))
	for _, d := range departures {
		dep, ok := departureTime(d)
		if !ok {
			continue
		}
		timed = append(timed, timedDeparture{departure: d, dep: dep})
	}

	// Show the soonest departure first.
	sort.SliceStable(timed, func(i, j int) bool {
		return timed[i].dep.Before(timed[j].dep)
	})

	for _, d := range timed {
		remaining := time.Until(d.dep)
		countdown := fmt.Sprintf("%d'", int(remaining.Minutes()))
		if remaining < 0 {
			countdown = "🚆"
		}
		fmt.Printf("%s %s %s\n", lineLabel(d.departure), d.departure.To, countdown)
	}
	return len(timed)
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
