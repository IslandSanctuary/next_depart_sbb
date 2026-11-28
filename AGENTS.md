# AGENTS.md — next_depart_sbb

## Project Overview

`next_depart_sbb` is a single-file Go CLI app that asks for a station name, confirms which station is meant, and shows the next 5 departures, in the style of a Swiss station departure board:

```
Station: peter-merian
Multiple stations found:
  1) Basel, Peter-Merian
  2) St. Peter-Molinis
Choose station [1-2]: 1
10 Rodersdorf, Station 🚆
11 Basel, St-Louis Grenze 2'
10 Dornach, Bahnhof 5'
```

Each line shows: **Line**, **Direction**, and **minutes from now until departure** (`5'`). Departures already in the past show a 🚆 emoji instead of a countdown.

## Data Source

- Station lookup: `https://transport.opendata.ch/v1/locations?query=<url-encoded name>&type=station`
- Departures: `https://transport.opendata.ch/v1/stationboard?station=<station id>&limit=5`
- No API key required
- Timetable data from opentransportdata.swiss; real-time data refreshed every ~30 seconds

## Behavior Specification

1. **Input**: Interactive prompt — print `Station: ` and read the station name from stdin.
2. **Station lookup**: `GET` the locations endpoint and keep the station matches.
   - No matches: print `No stations found for "<name>"` and exit non-zero.
   - One match: print `Found: <name>` and ask `Use this station? [Y/n]:`; empty, `y`, or `yes` accepts, while `n` or `no` prompts for a station name again.
   - Multiple matches: print a numbered list and ask `Choose station [1-N]:`; invalid choices prompt again.
3. **Fetch**: `GET` the stationboard endpoint for the selected station ID with `limit=5`.
4. **Countdown logic**:
   - Use real-time when available: `stop.prognosis.departure` if present, otherwise the scheduled `stop.departureTimestamp` (Unix seconds).
   - Minutes = floor of time until departure (`int(time.Until(dep).Minutes())`).
   - Negative (past) departures print `🚆` instead of a minute count.
5. **Output format**: `Line Direction minutes'` — e.g. `10 Dornach, Bahnhof 5'`, ordered from the lowest number of minutes to the highest.

## Conventions

- **Standard library only** — no external dependencies.
- **Single file**: all code lives in `main.go`.
- The API's ISO timestamps use the layout `2006-01-02T15:04:05-0700` (offset like `+0100` without a colon).
- Handle errors gracefully: HTTP failures, JSON parse errors, an empty station lookup, and an empty stationboard should print a friendly message such as `No stations found for "xyz"` or `No departures found for "xyz"` and exit non-zero.

## Build & Run

```sh
# Build a binary
go build -o next_depart_sbb .

# Run (builds and runs in one step)
go run .

# Run non-interactively (pipe the station name and selection)
printf 'peter-merian\n1\n' | go run .
```

## Lint & Format

```sh
go vet ./...
go fmt ./...
```

## Development Tooling

This repo ships its own agents and skills (under `.opencode/`):

- **`reviewer` subagent** — read-only code review against this spec. Run it on changes before committing.
- **`qa` subagent** — end-to-end smoke tests of the built binary against the live API. Run it after building.
- **`run` skill** — how to run the app (including non-interactively piping the station name and selection).
- **`build` skill** — vet/format checks, binary build, smoke test, cross-compilation.
- **`test` skill** — the full smoke-test case list (station selection, fuzzy names, umlauts, unknown station, empty input, real-time sanity).
- **`release` skill** — versioning, cross-compile, tagging, and GitHub release procedure.

Typical loop: use `build` → `reviewer` on the diff → commit → `qa` on the built binary.
