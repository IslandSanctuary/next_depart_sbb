---
name: Test next_depart_sbb
description: Smoke-test procedure for the built CLI against the live SBB API, with concrete cases and expected outcomes
---

# Test next_depart_sbb

Build first if the binary is missing or stale (`go build -o next_depart_sbb .`), then run every case below. The app reads the station name from stdin, so pipe it in. All commands run from the project root.

## Test cases

### 1. Happy path — known station

```sh
echo "peter-merian" | ./next_depart_sbb
```

**Pass:** the `Station: ` prompt appears, followed by up to 5 departure lines. Every line matches:

```
^\S+ .+ (\d+'|🚆)$
```

e.g. `10 Dornach, Bahnhof 5'` or `10 Rodersdorf, Station 🚆`. The minute countdowns must be non-decreasing from top to bottom, with `🚆` (past) entries first. Exit code 0.

### 2. Partial / fuzzy station name

```sh
echo "zurich" | ./next_depart_sbb
```

**Pass:** the API fuzzy-matches `zurich` to Zürich HB; departures print and exit code is 0. A station query that resolves differently than the user typed is fine — the resolved station just has to have departures.

### 3. Station with umlauts

```sh
echo "Zürich HB" | ./next_depart_sbb
```

**Pass:** departures print, exit code 0. This verifies URL-encoding of special characters.

### 4. Unknown station

```sh
echo "xyzzy" | ./next_depart_sbb; echo "exit=$?"
```

**Pass:** a friendly message such as `No departures found for "xyzzy"` (no Go panic, no stack trace), exit code is non-zero.

### 5. Empty input

```sh
echo "" | ./next_depart_sbb; echo "exit=$?"
```

**Pass:** handled gracefully — either an empty-station error message or the API's empty result message, non-zero exit, no panic.

### 6. Real-time sanity check

Run case 1, then immediately:

```sh
curl -s "https://transport.opendata.ch/v1/stationboard?station=peter-merian&limit=5" | head -c 2000
```

**Pass:** the shown countdowns are consistent with the API's departure times and current real-time prognosis (±1 minute tolerance). If a departure the API lists as delayed by 5' shows no delay at all in the countdown, that's a finding.

## Reporting

Summarize as a table — case, pass/fail/blocked, and for failures the exact command, observed output, and expected output. Do not fix failures; report them.
