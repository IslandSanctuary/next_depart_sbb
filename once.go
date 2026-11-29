package main

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"os"
	"strconv"
	"strings"
)

var errNoInput = errors.New("no input provided")

// runOnce implements the original prompt-and-print flow.
func runOnce(args []string) error {
	scanner := bufio.NewScanner(os.Stdin)

	ctx := context.Background()
	query := strings.Join(args, " ")
	var station stationMatch
	var err error
	if query != "" {
		station, err = lookupStation(ctx, scanner, query)
	} else {
		station, err = selectStation(ctx, scanner)
	}
	if err != nil {
		return err
	}

	departures, err := fetchDepartures(ctx, station)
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

func selectStation(ctx context.Context, scanner *bufio.Scanner) (stationMatch, error) {
	query, err := readStation(scanner)
	if err != nil {
		return stationMatch{}, err
	}
	return lookupStation(ctx, scanner, query)
}

func lookupStation(ctx context.Context, scanner *bufio.Scanner, query string) (stationMatch, error) {
	matches, err := fetchStations(ctx, query)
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
		return selectStation(ctx, scanner)
	}

	return pickStation(scanner, matches)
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

func printDepartures(departures []departure) int {
	timed := timedDepartures(departures)
	for _, d := range timed {
		fmt.Printf("%s %s %s\n", lineLabel(d.departure), d.departure.To, countdown(d.dep))
	}
	return len(timed)
}
