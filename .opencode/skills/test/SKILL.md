---
name: Test next_depart_sbb
description: Smoke-test procedure for the built CLI against the live SBB API, with concrete cases and expected outcomes
---

# Test next_depart_sbb

Build first if the binary is missing or stale (`go build -o next_depart_sbb .`), then run every case below. The app reads the station name and any selection or confirmation from stdin, so pipe all lines in. For multiple matches, the second line is the 1-based choice; for a single match, it is `y`/`n` or an empty line. All commands run from the project root.

## Test cases

### 1. Happy path — multiple matches

```sh
printf 'peter-merian\n1\n' | ./next_depart_sbb
```

**Pass:** the `Station: ` prompt appears, followed by `Multiple stations found:`, a numbered list (for this query: `1) Basel, Peter-Merian`, `2) St. Peter-Molinis`), and a `Choose station [1-2]:` prompt. After choosing 1, up to 5 departure lines print and exit code is 0. Every departure line matches:

```
^\S+ .+ (\d+'|🚆)$
```

e.g. `10 Dornach, Bahnhof 5'` or `10 Rodersdorf, Station 🚆`. The minute countdowns must be non-decreasing from top to bottom, with `🚆` (past) entries first.

### 2. Pick a different match

```sh
printf 'peter-merian\n2\n' | ./next_depart_sbb
```

**Pass:** choosing 2 selects `St. Peter-Molinis`; its departures print and exit code is 0.

### 3. Invalid selection

```sh
printf 'peter-merian\n0\n99\nx\n1\n' | ./next_depart_sbb
```

**Pass:** each invalid choice prints a range message and re-prompts; entering `1` then prints departures and exits 0.

### 4. Partial / fuzzy station name

```sh
printf 'zurich\n1\n' | ./next_depart_sbb
```

**Pass:** the list contains `Zürich HB`; selecting it prints departures and exit code is 0. A station query that resolves differently than the user typed is fine — the resolved station just has to have departures.

### 5. Station with umlauts

```sh
printf 'Zürich HB\n1\n' | ./next_depart_sbb
```

**Pass:** departures print, exit code 0. This verifies URL-encoding of special characters.

### 6. Unknown station

```sh
printf 'xyzzy\n' | ./next_depart_sbb; echo "exit=$?"
```

**Pass:** a friendly message such as `No stations found for "xyzzy"` (no Go panic, no stack trace), exit code is non-zero.

### 7. Empty input

```sh
printf '\n' | ./next_depart_sbb; echo "exit=$?"
```

**Pass:** handled gracefully — an empty-station error message, non-zero exit, no panic.

### 8. Single-match confirmation

```sh
printf 'Gornergrat\ny\n' | ./next_depart_sbb
printf 'Gornergrat\nn\nGornergrat\ny\n' | ./next_depart_sbb
printf 'Gornergrat\nmaybe\ny\n' | ./next_depart_sbb
```

**Pass:** the locations API returns exactly one match for `Gornergrat`. The app prints `Found: Gornergrat` and asks `Use this station? [Y/n]:`; `y` proceeds to departures, `n` prompts for a new station name, and an invalid answer prints `Please answer y or n.` and re-prompts. Exit code 0 when confirmed.

### 9. Real-time sanity check

Run case 1, then immediately:

```sh
curl -s "https://transport.opendata.ch/v1/stationboard?station=8588071&limit=5" | head -c 2000
```

**Pass:** the shown countdowns are consistent with the API's departure times and current real-time prognosis (±1 minute tolerance). If a departure the API lists as delayed by 5' shows no delay at all in the countdown, that's a finding.

## Reporting

Summarize as a table — case, pass/fail/blocked, and for failures the exact command, observed output, and expected output. Do not fix failures; report them.
