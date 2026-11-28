---
name: Run next_depart_sbb
description: Run next_depart_sbb — the interactive TUI by default, or the one-shot `once` mode for scripting
---

# Run next_depart_sbb

The app has two modes:

- **TUI (default when stdin is a terminal)**: an interactive departure board that tracks the stations configured in `~/.config/next_depart_sbb/config.json`. Keys: `a` add station, `d` delete focused station, `r` refresh now, `tab`/`↑`/`↓` switch focus, `q`/`Esc` quit. Boards refresh every 60 s (`-refresh 10s` overrides).
- **One-shot (`once`)**: prompts for a station name (or takes it as an argument) and prints the next 5 departures.

## Steps

1. Run the TUI from the project root (needs a real terminal):

   ```sh
   go run .
   ```

   or with a compiled binary:

   ```sh
   ./next_depart_sbb
   ```

2. Run one-shot mode non-interactively (e.g. from an agent) by piping the station name plus the selection or confirmation:

   ```sh
   printf 'peter-merian\n1\n' | go run . once
   ```

   Station names are fuzzy-matched by the API, so a query often returns several stations. Pipe `y` (or an empty line) for the single-match confirmation, or the number of the desired match when a list is shown. A station name can also be passed as an argument: `go run . once peter-merian` (still prompts for the selection/confirmation when the query is ambiguous).

3. Without a subcommand, the binary auto-detects: terminal → TUI, pipe → `once`:

   ```sh
   printf 'peter-merian\n1\n' | ./next_depart_sbb
   ```

4. If a compiled binary exists, prefer it over `go run`. Rebuild it with the `build` skill if the source has changed since the last build.

## Expected one-shot output

```
Station: peter-merian
Multiple stations found:
  1) Basel, Peter-Merian
  2) St. Peter-Molinis
Choose station [1-2]: 1
10 Rodersdorf, Station 🚆
11 Basel, St-Louis Grenze 2'
11 Basel, Dreispitz 4'
10 Dornach, Bahnhof 5'
10 Dornach, Bahnhof 8'
```

- When exactly one station matches, the app prints `Found: <name>` and asks `Use this station? [Y/n]:` instead of showing a list; pipe `y` or an empty line to confirm rather than a number.
- Minutes are the countdown from now until departure (real-time when available).
- A 🚆 emoji means the departure is already in the past.

## Notes

- The app needs network access to `https://transport.opendata.ch` (no API key required).
- An unknown station produces `No stations found for "<name>"` and a non-zero exit code — that is expected behavior, not a bug.
- The TUI cannot run without a terminal; use `once` (or a pipe) in non-interactive contexts.
