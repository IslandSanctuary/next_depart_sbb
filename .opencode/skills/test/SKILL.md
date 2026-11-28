---
name: Test next_depart_sbb
description: Smoke-test procedure for the built CLI against the live SBB API — one-shot `once` cases plus a scripted TUI run
---

# Test next_depart_sbb

Build first if the binary is missing or stale (`go build -o next_depart_sbb .`), then run every case below. All one-shot commands run from the project root and use the `once` subcommand. The app reads the station name and any selection or confirmation from stdin, so pipe all lines in. For multiple matches, the second line is the 1-based choice; for a single match, it is `y`/`n` or an empty line.

## One-shot test cases (`once`)

### 1. Happy path — multiple matches

```sh
printf 'peter-merian\n1\n' | ./next_depart_sbb once
```

**Pass:** the `Station: ` prompt appears, followed by `Multiple stations found:`, a numbered list (for this query: `1) Basel, Peter-Merian`, `2) St. Peter-Molinis`), and a `Choose station [1-2]:` prompt. After choosing 1, up to 5 departure lines print and exit code is 0. Every departure line matches:

```
^\S+ .+ (\d+'|🚆)$
```

e.g. `10 Dornach, Bahnhof 5'` or `10 Rodersdorf, Station 🚆`. The minute countdowns must be non-decreasing from top to bottom, with `🚆` (past) entries first.

### 2. Pick a different match

```sh
printf 'peter-merian\n2\n' | ./next_depart_sbb once
```

**Pass:** choosing 2 selects `St. Peter-Molinis`; its departures print and exit code is 0.

### 3. Invalid selection

```sh
printf 'peter-merian\n0\n99\nx\n1\n' | ./next_depart_sbb once
```

**Pass:** each invalid choice prints a range message and re-prompts; entering `1` then prints departures and exits 0.

### 4. Partial / fuzzy station name

```sh
printf 'zurich\n1\n' | ./next_depart_sbb once
```

**Pass:** the list contains `Zürich HB`; selecting it prints departures and exit code is 0. A station query that resolves differently than the user typed is fine — the resolved station just has to have departures.

### 5. Station with umlauts

```sh
printf 'Zürich HB\n1\n' | ./next_depart_sbb once
```

**Pass:** departures print, exit code 0. This verifies URL-encoding of special characters.

### 6. Unknown station

```sh
printf 'xyzzy\n' | ./next_depart_sbb once; echo "exit=$?"
```

**Pass:** a friendly message such as `No stations found for "xyzzy"` (no Go panic, no stack trace), exit code is non-zero.

### 7. Empty input

```sh
printf '\n' | ./next_depart_sbb once; echo "exit=$?"
```

**Pass:** handled gracefully — an empty-station error message, non-zero exit, no panic.

### 8. Single-match confirmation

```sh
printf 'Gornergrat\ny\n' | ./next_depart_sbb once
printf 'Gornergrat\nn\nGornergrat\ny\n' | ./next_depart_sbb once
printf 'Gornergrat\nmaybe\ny\n' | ./next_depart_sbb once
```

**Pass:** the locations API returns exactly one match for `Gornergrat`. The app prints `Found: Gornergrat` and asks `Use this station? [Y/n]:`; `y` proceeds to departures, `n` prompts for a new station name, and an invalid answer prints `Please answer y or n.` and re-prompts. Exit code 0 when confirmed.

### 9. Station name as argument

```sh
printf '1\n' | ./next_depart_sbb once peter-merian
```

**Pass:** no `Station: ` prompt; the argument is used as the query, the numbered list and `Choose station` prompt appear, and choosing 1 prints departures with exit code 0.

### 10. Bare invocation falls back to once mode when piped

```sh
printf 'peter-merian\n1\n' | ./next_depart_sbb
```

**Pass:** because stdin is not a terminal, the binary runs one-shot mode and behaves exactly like case 1.

### 11. Real-time sanity check

Run case 1, then immediately:

```sh
curl -s "https://transport.opendata.ch/v1/stationboard?station=8588071&limit=5" | head -c 2000
```

**Pass:** the shown countdowns are consistent with the API's departure times and current real-time prognosis (±1 minute tolerance). If a departure the API lists as delayed by 5' shows no delay at all in the countdown, that's a finding.

## TUI smoke test

The TUI needs a real terminal; drive it through a pty with `tmux` (or `script`). Use a throwaway config dir so the test does not touch the real one — set `HOME` (or `XDG_CONFIG_HOME`) to a temp dir for the duration:

```sh
export XDG_CONFIG_HOME=$(mktemp -d)
tmux new-session -d -s nds 'next_depart_sbb -refresh 5s'
sleep 3
tmux send-keys -t nds a
sleep 1
tmux send-keys -t nds 'peter-merian' Enter
sleep 3
tmux send-keys -t nds Enter        # pick the first match
sleep 3
tmux capture-pane -t nds -p        # expect a bordered panel "Basel, Peter-Merian" with 5 departure rows
test -f "$XDG_CONFIG_HOME/next_depart_sbb/config.json" && cat "$XDG_CONFIG_HOME/next_depart_sbb/config.json"
tmux send-keys -t nds q
tmux kill-session -t nds
```

**Pass:**

- a bordered panel titled with the station name renders with up to 5 rows matching `^\s*\S+\s+.+(🚆|\d+')`;
- the config file exists and contains the station's `id` and `name` as JSON;
- pressing `d` removes the panel and updates the config; `q` exits cleanly (tmux session ends, exit code 0);
- with the API unreachable (e.g. block the host), the panel keeps its last rows and shows a `⚠` instead of crashing — verify by pointing `https_proxy` at a dead port, or simply trust case-level coverage if the network cannot be sabotaged safely; report as *blocked* otherwise.

## Reporting

Summarize as a table — case, pass/fail/blocked, and for failures the exact command, observed output, and expected output. Do not fix failures; report them.
