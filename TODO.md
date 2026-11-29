# TODO — interactive TUI implementation

Status: **complete.** All eight tasks below are implemented on the
`feature/tui-implementation` branch and verified with `go test -race`, the
`build` skill, the `reviewer` subagent, and the `qa` smoke suite. The roadmap
is kept as the design/acceptance record.

Roadmap for the TUI work set up in PR #4. Each task is one short session: one
commit/PR, and the repo stays building, vet-clean, and smoke-testable after
every step. Tasks stack in order; 2 and 3 are independent of each other but
both need 1 first.

| # | Task | Files | Done when |
|---|------|-------|-----------|
| 1 | Extract `once` mode + subcommand routing | `main.go`, `once.go` | One-shot test cases pass via `once`, incl. station-as-arg and bare-pipe fallback |
| 2 | `api.go`: client with retry/backoff | `api.go`, `api_test.go` | Once cases still pass; httptest proves 5xx→retry, 4xx→no-retry, bad JSON→error |
| 3 | `config.go`: XDG persistence | `config.go`, `config_test.go` | Unit tests: round-trip, missing file→empty, corrupt→error, atomic write leaves no temp files |
| 4 | TUI skeleton: boards, refresh, countdown | `tui.go`, `main.go` | tmux smoke: one panel per configured station, 1 s countdown tick, `q` exits 0 |
| 5 | Add/remove stations with persistence | `tui.go` | tmux `a`-flow adds panel + writes config; `d` removes + saves; restart shows persisted station |
| 6 | Failure recovery & hardening | `tui.go`, `api.go` | Dead-proxy tmux run keeps stale rows + ⚠, no crash; `QueueUpdateDraw` everywhere; vet + `go test -race` clean |
| 7 | README + docs sync | `README.md`, `AGENTS.md` | README examples copy-paste verified; `go mod tidy` promotes tview/tcell to direct deps |
| 8 | Full QA + review | — | `build` skill → `reviewer` → `qa` (one-shot + TUI) → findings fixed → merged |

## Details

**1 — Extract `once` mode (≈45–60 min).** Move prompt/confirm/pick/print into
`once.go` essentially unchanged. `main.go` gains routing: `once [station...]`
uses args as the query; bare invocation falls back to `once` when stdin is not
a terminal. Temporary, commit-noted deviation: bare *terminal* invocation still
runs `once` until task 4 lands the TUI.

**2 — API client (≈45–60 min).** Types and fetching move to `api.go`:
context-aware generic `fetchJSON`, 15 s timeout, 3 attempts with 500 ms/1 s
backoff, no 4xx retries; a concurrent all-stations fetch helper for the TUI;
`countdown`/`lineLabel` helpers. Verified with httptest, not just the live API.

**3 — Config (≈30–45 min).** `configPath` (XDG), `loadConfig` (missing →
empty, corrupt → error, drop invalid entries), `saveConfig` (temp file +
rename, mode 0600). Standalone; not yet wired into a command.

**4 — TUI skeleton (≈60–90 min, largest).** tview app: header, one bordered
table per configured station, status bar with last refresh, empty-state hint;
startup + 60 s concurrent refresh (`-refresh <duration>` flag), results via
channel → `QueueUpdateDraw`; 1 s local countdown re-render; keys `q`/`Esc`,
`r`, `tab`/arrows for focus. If the session overflows, cut the status-bar
clock detail first.

**5 — Add/remove flows (≈45–60 min).** `a` → modal input → locations search →
numbered match list → Enter → append + atomic save + immediate fetch. `d`
removes the focused panel and saves. Esc cancels; "no matches" and search
errors stay inside the modal.

**6 — Recovery pass (≈45 min).** Failed fetch keeps last good rows, `⚠` in the
panel title, error in the status bar, automatic retry next tick; context
cancellation for in-flight fetches on quit/delete; `-refresh` validation
(reject ≤ 0). Verified with `https_proxy` pointed at a dead port under tmux.

**7 — README (≈30–45 min).** Full rewrite: overview, install/build, both modes
with examples, key table, config path + JSON format, refresh/recovery
behavior, data source, dev loop. Plus final `go mod tidy` and any `AGENTS.md`
deltas discovered during implementation.

**8 — QA + review (≈30–60 min).** The standard repo loop at full breadth;
per-task verification only runs the relevant subset.

## Scope discipline

Each task deliberately excludes the next one's concerns — task 4 ships no
modals, task 2 touches no config, and no new dependencies beyond the pinned
tview/tcell. PR strategy: one small PR per task, stacking on the previous.
