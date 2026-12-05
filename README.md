# next_depart_sbb

A small Go CLI for the next SBB departures. It has two modes:

- **Interactive departure board** (default on a terminal): one bordered panel
  per tracked station, five upcoming departures each, refreshed in the
  background.
- **One-shot mode** (`once`): prompt for a station and print the next five
  departures, suitable for scripting.

No API key is required.

## Build and install

Requires Go 1.27.4 or newer (matching `go.mod`).

```sh
git clone https://github.com/IslandSanctuary/next_depart_sbb.git
cd next_depart_sbb
go build -o next_depart_sbb .
```

Or install the latest version directly:

```sh
go install github.com/IslandSanctuary/next_depart_sbb@latest
```

## Interactive board

```sh
./next_depart_sbb
./next_depart_sbb -refresh 30s
```

On first start the board is empty; press `a` to search for and add a station.
The selection is saved immediately.

| Key | Action |
|-----|--------|
| `a` | Add a station: type a query, then pick from the numbered matches |
| `d` | Delete the focused station |
| `r` | Refresh now |
| `tab` / `↓` / `↑` | Move focus between station panels |
| `q` / `Esc` | Quit |

Inside the add-station dialog, `Enter` searches or selects a match and `Esc`
cancels. A duplicate station is reported inside the dialog and not added.

Each panel shows `Line`, `Direction`, scheduled/real-time `Departs` time, and
the minutes remaining. On short terminals the board scrolls to keep the
focused panel visible. Countdowns are recalculated locally every second from
cached departure times; only the periodic refresh talks to the network.

### Refresh and failure behavior

- Fetches run on startup, every 60 seconds (override with `-refresh`), when
  `r` is pressed, and immediately after adding or deleting a station. The
  interval must be positive.
- A failed fetch keeps the last good rows on screen, marks the panel title with
  `⚠`, and puts the error in the status bar. The next tick retries
  automatically.
- Each HTTP attempt has a 15 second timeout; failures are retried up to three
  times with 500 ms / 1 s backoff for network and 5xx errors. 4xx responses and
  malformed JSON fail immediately.
- A corrupt or unreadable config file prints a warning and starts with an empty
  board instead of crashing.

## One-shot mode

Without arguments `once` prompts for a station name:

```sh
./next_depart_sbb once
```

A station can also be passed directly:

```sh
./next_depart_sbb once peter-merian
```

For scripts, pipe the prompts:

```sh
printf 'peter-merian\n1\n' | ./next_depart_sbb once
```

The station name is fuzzy-matched. Multiple matches show a numbered list and
ask for a choice; a single match asks for confirmation (`[Y/n]`). Output is one
line per departure, soonest first:

```text
10 Rodersdorf, Station 🚆
11 Basel, St-Louis Grenze 2'
11 Basel, Dreispitz 4'
10 Dornach, Bahnhof 5'
10 Dornach, Bahnhof 8'
```

Minutes are calculated from real time when available, otherwise from the
scheduled timestamp. `🚆` marks a departure that is already in the past.
Unknown stations and empty results exit non-zero with a friendly message.

When stdin is not a terminal and no subcommand is given, the binary falls back
to `once` automatically:

```sh
printf 'peter-merian\n1\n' | ./next_depart_sbb
```

## Configuration

Tracked stations live in:

```text
$XDG_CONFIG_HOME/next_depart_sbb/config.json
```

If `XDG_CONFIG_HOME` is unset or relative, the fallback is
`~/.config/next_depart_sbb/config.json` (on every platform, including macOS).

```json
{
  "stations": [
    { "id": "8588071", "name": "Basel, Peter-Merian" }
  ]
}
```

Every add and delete is written atomically through a mode-0600 temporary file
and a rename. Invalid entries are dropped when the file is loaded.

## Data source

Station lookup and departures come from the public
[opendata.ch transport API](https://transport.opendata.ch):

- `https://transport.opendata.ch/v1/locations?query=<name>&type=station`
- `https://transport.opendata.ch/v1/stationboard?station=<id>&limit=5`

Timetable data is provided by opentransportdata.swiss; real-time data is
refreshed upstream roughly every 30 seconds.

### Data licenses and attribution

- The transport API itself is free software by
  [Opendata.ch](https://opendata.ch/), licensed under the MIT license
  ([source](https://gitlab.com/opendata.ch/Transport)). This project is not
  affiliated with, or endorsed by, Opendata.ch, SBB, or opentransportdata.swiss.
- The timetable and real-time data behind the API are published as open data on
  [opentransportdata.swiss](https://opentransportdata.swiss/) and are governed
  by its [terms of use](https://opentransportdata.swiss/en/terms-of-use). Those
  terms require citing the source whenever the data is used, so this project
  acknowledges: **Timetable data: opentransportdata.swiss**. The same citation
  is shown inside the iOS app's About page.
- The API asks clients to cache what they can; the CLI respects this by
  refreshing at most once per interval (60 s by default) and rendering
  countdowns locally between refreshes.

## License

The code in this repository is released under the [MIT license](LICENSE).
The data licenses above apply to the timetable and real-time data the app
displays; they are separate from the license of this code.

## Development

Source layout:

| File | Purpose |
|------|---------|
| `main.go` | Entry point, flags, subcommand routing |
| `once.go` | One-shot prompt/confirm/pick/print flow |
| `api.go` | opendata.ch client, retries, departure helpers |
| `config.go` | XDG config load/save with atomic writes |
| `tui.go` | tview board, refresh loop, add/remove dialogs |

Common commands:

```sh
go build -o next_depart_sbb .
go vet ./...
go test ./...
go test -race ./...
go fmt ./...
go mod tidy
```

The repo also ships agent tooling under `.opencode/`:

- `build` / `run` / `test` / `release` skills for the day-to-day loop;
- a read-only `reviewer` subagent for spec-aware code review;
- a `qa` subagent for end-to-end smoke tests against the live API;
- `ios-build` / `ios-run` / `ios-test` skills, an `ios-reviewer` subagent, and an
  `ios-qa` subagent for the SwiftUI apps in `ios/` — see `ios/AGENTS.md`.
