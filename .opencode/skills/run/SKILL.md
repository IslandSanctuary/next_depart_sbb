---
name: Run next_depart_sbb
description: Run the next_depart_sbb CLI app, which prompts for a station name and shows the next 5 departures
---

# Run next_depart_sbb

## Steps

1. Run the app from the project root:

   ```sh
   go run .
   ```

   The app prints `Station: ` and waits for input on stdin.

2. If running non-interactively (e.g. from an agent), pipe the station name:

   ```sh
   echo "peter-merian" | go run .
   ```

   Station names are fuzzy-matched by the API — partial names like `peter-merian` or `Zürich HB` both work.

3. If a compiled binary exists, prefer it over `go run`:

   ```sh
   ./next_depart_sbb
   ```

   Rebuild it with the `build` skill if `main.go` has changed since the last build.

## Expected output

```
Station: peter-merian
10 Dornach, Bahnhof 5'
11 Basel, St-Louis Grenze 2'
11 Basel, Dreispitz 4'
10 Rodersdorf, Station 🚆
10 Dornach, Bahnhof 8'
```

- Minutes are the countdown from now until departure (real-time when available).
- A 🚆 emoji means the departure is already in the past.

## Notes

- The app needs network access to `https://transport.opendata.ch` (no API key required).
- An unknown station produces `No departures found for "<name>"` and a non-zero exit code — that is expected behavior, not a bug.
- Do not add a loop or watch mode; a single query per invocation is the intended usage.
