# AGENTS.md — next_depart_sbb

## Project Overview

`next_depart_sbb` is a single-file Go CLI app that asks for a station name and shows the next 5 departures from that station, in the style of a Swiss station departure board:

```
Station: peter-merian
10 Rodersdorf, Station 🚆
11 Basel, St-Louis Grenze 2'
10 Dornach, Bahnhof 5'
```

Each line shows: **Line**, **Direction**, and **minutes from now until departure** (`5'`). Departures already in the past show a 🚆 emoji instead of a countdown.

## Data Source

- API: `https://transport.opendata.ch/v1/stationboard?station=<url-encoded name>&limit=5`
- No API key required
- Timetable data from opentransportdata.swiss; real-time data refreshed every ~30 seconds

## Behavior Specification

1. **Input**: Interactive prompt — print `Station: ` and read the station name from stdin.
2. **Fetch**: `GET` the stationboard endpoint with `limit=5`.
3. **Countdown logic**:
   - Use real-time when available: `stop.prognosis.departure` if present, otherwise the scheduled `stop.departureTimestamp` (Unix seconds).
   - Minutes = floor of time until departure (`int(time.Until(dep).Minutes())`).
   - Negative (past) departures print `🚆` instead of a minute count.
4. **Output format**: `Line Direction minutes'` — e.g. `10 Dornach, Bahnhof 5'`, ordered from the lowest number of minutes to the highest.

## Conventions

- **Standard library only** — no external dependencies.
- **Single file**: all code lives in `main.go`.
- The API's ISO timestamps use the layout `2006-01-02T15:04:05-0700` (offset like `+0100` without a colon).
- Handle errors gracefully: HTTP failures, JSON parse errors, and empty stationboard (unknown station) should print a friendly message such as `No departures found for "xyz"` and exit non-zero.

## Build & Run

```sh
# Build a binary
go build -o next_depart_sbb .

# Run (builds and runs in one step)
go run .

# Run non-interactively (pipe the station name)
echo "peter-merian" | go run .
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
- **`run` skill** — how to run the app (including non-interactive piping of the station name).
- **`build` skill** — vet/format checks, binary build, smoke test, cross-compilation.
- **`test` skill** — the full smoke-test case list (happy path, fuzzy names, umlauts, unknown station, empty input, real-time sanity).
- **`release` skill** — versioning, cross-compile, tagging, and GitHub release procedure.

Typical loop: use `build` → `reviewer` on the diff → commit → `qa` on the built binary.
