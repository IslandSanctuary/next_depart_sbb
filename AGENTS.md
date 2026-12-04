# AGENTS.md — next_depart_sbb

## Project Overview

`next_depart_sbb` is a Go CLI with two modes, plus a native SwiftUI companion
app:

1. **Interactive TUI** (default when stdin is a terminal): an ncurses-style
   departure board built with [tview](https://github.com/rivo/tview) that
   tracks a configurable set of stations. One bordered panel per station,
   each showing the next 5 departures (`Line  Direction  Departs  In`), plus
   a status bar with the last refresh time and per-station error markers.

   Keys: `a` add station (search → pick → saved to config), `d` delete the
   focused station (saved), `r` refresh now, `tab`/`↑`/`↓` switch focus,
   `q`/`Esc` quit.

2. **One-shot mode** (`once [station...]`): the original prompt-and-print
   behavior — look up a station, confirm/pick the match, print the next 5
   departures as `Line Direction minutes'` lines:

   ```
   10 Rodersdorf, Station 🚆
   11 Basel, St-Louis Grenze 2'
   10 Dornach, Bahnhof 5'
   ```

   Each line shows: **Line**, **Direction**, and **minutes from now until
   departure** (`5'`). Departures already in the past show a 🚆 emoji instead
   of a countdown. When stdin is not a terminal and no subcommand is given,
   the binary falls back to `once` automatically, so
   `printf 'peter-merian\n1\n' | next_depart_sbb` keeps working.

3. **iOS and watchOS apps** (`ios/`): SwiftUI host apps with WidgetKit
   extensions that port the same data layer and countdown behavior to the home
   screen and watch face. They are built with XcodeGen, use no third-party
   dependencies, and have their own instructions in `ios/AGENTS.md`. The design
   contract and milestone roadmap live in `docs-ios-widgets-plan.md`. The Go
   files and the `ios/` tree are independent — neither builds the other.

## Data Source

- Station lookup: `https://transport.opendata.ch/v1/locations?query=<url-encoded name>&type=station`
- Departures: `https://transport.opendata.ch/v1/stationboard?station=<station id>&limit=5`
- No API key required
- Timetable data from opentransportdata.swiss; real-time data refreshed every ~30 seconds
- The iOS apps reuse the same endpoints; see `ios/AGENTS.md`.

## Behavior Specification

### TUI mode

1. **Config**: tracked stations live in the XDG config file
   `~/.config/next_depart_sbb/config.json`:

   ```json
   { "stations": [ { "id": "8588071", "name": "Basel, Peter-Merian" } ] }
   ```

   - Missing file → start with an empty board and an empty-state hint (`press a`).
   - Corrupt file → print a warning and start empty; never crash.
   - Every add/delete is saved **atomically** (temp file + rename, mode 0600).
2. **Refresh**: all stations are fetched concurrently every **60 s** (default;
   overridable with `-refresh <duration>`), on startup, and on `r`. Countdowns
   re-render locally every 1 s from cached timestamps — no network traffic.
3. **Failure recovery**: a failed fetch never wipes a station's panel. The last
   good rows stay on screen, the panel title gets a `⚠`, and the error appears
   in the status bar; the next tick retries automatically. HTTP layer: 15 s
   timeout, 3 attempts with backoff on network/5xx errors, no retry on 4xx.
4. **Add-station flow**: modal input → locations search → numbered match list
   → Enter selects → appended to config and saved immediately → board appears
   and fetches right away.
5. All UI mutations happen on the tview application goroutine
   (`QueueUpdateDraw`); fetch goroutines only send results over a channel.

### One-shot mode (`once`)

1. **Input**: `once [station...]` uses the args as the query; without args it
   prints `Station: ` and reads the station name from stdin.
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

- **File layout** (multi-file; the old single-file rule is retired):
  - `main.go` — entry point, subcommand routing, flags
  - `once.go` — one-shot mode (prompt/confirm/pick/print)
  - `api.go` — opendata.ch client with retry/backoff, response types, departure helpers
  - `config.go` — XDG config load/save (atomic writes)
  - `tui.go` — tview UI, refresh loop, failure recovery
- **Dependencies**: standard library plus `github.com/rivo/tview` and
  `github.com/gdamore/tcell/v2` (already pinned in `go.mod`). No other
  third-party dependencies.
- The API's ISO timestamps use the layout `2006-01-02T15:04:05-0700` (offset like `+0100` without a colon).
- Handle errors gracefully: HTTP failures, JSON parse errors, an empty station lookup, and an empty stationboard should print a friendly message such as `No stations found for "xyz"` or `No departures found for "xyz"` and exit non-zero (one-shot mode); the TUI keeps stale data and shows the error instead.

## Build & Run

```sh
# Build a binary
go build -o next_depart_sbb .

# Run the TUI (terminal required)
./next_depart_sbb

# Run one-shot mode (builds and runs in one step)
go run . once
printf 'peter-merian\n1\n' | go run . once

# Non-interactively without the subcommand (stdin is not a terminal → once mode)
printf 'peter-merian\n1\n' | go run .
```

## Lint & Format

```sh
go vet ./...
go fmt ./...
go mod tidy   # after adding/removing imports
```

## Development Tooling

This repo ships its own agents and skills (under `.opencode/`):

**Go CLI**

- **`reviewer` subagent** — read-only code review against this spec. Run it on changes before committing.
- **`qa` subagent** — end-to-end smoke tests of the built binary against the live API (one-shot cases + a scripted TUI run). Run it after building.
- **`run` skill** — how to run both modes (including non-interactively piping the station name and selection).
- **`build` skill** — vet/format checks, binary build, smoke test, cross-compilation.
- **`test` skill** — the full smoke-test case list (one-shot cases + TUI smoke test).
- **`release` skill** — versioning, cross-compile, tagging, and GitHub release procedure.

Typical loop: use `build` → `reviewer` on the diff → commit → `qa` on the built binary.

**iOS and watchOS apps** (`ios/`, see `ios/AGENTS.md`)

- **`ios-reviewer` subagent** — read-only review of Swift/XcodeGen changes against the widget spec and the Go behavior it mirrors.
- **`ios-qa` subagent** — builds the apps and smoke-tests them in simulators, reporting a pass/fail table.
- **`ios-build` skill** — generate the project, build both app schemes, run the unit tests. Stops and asks if `xcodegen` is missing.
- **`ios-test` skill** — launch/embedding smoke tests on iOS and watchOS simulators, plus the manual-only checks.
- **`ios-run` skill** — open the project in Xcode, or install and launch the apps with `simctl`.

Typical loop: use `ios-build` → `ios-reviewer` on the diff → commit → `ios-qa` on the built products.
