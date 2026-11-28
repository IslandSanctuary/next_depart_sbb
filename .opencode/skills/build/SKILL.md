---
name: Build next_depart_sbb
description: Build the next_depart_sbb Go CLI into a binary, including vet/format checks and a smoke test
---

# Build next_depart_sbb

## Steps

1. Make sure module dependencies are available and the code is clean:

   ```sh
   go mod download
   go vet ./...
   go fmt ./...
   ```

   Fix any vet findings before continuing; `go fmt` rewrites files in place. Run `go mod tidy` after changing imports.

2. Build the binary from the project root:

   ```sh
   go build -o next_depart_sbb .
   ```

   The output binary is `next_depart_sbb` in the project root (already gitignored).

3. Smoke-test the fresh binary in one-shot mode by piping a station name and the matching selection:

   ```sh
   printf 'peter-merian\n1\n' | ./next_depart_sbb once
   ```

   Expect five departure lines like `10 Dornach, Bahnhof 5'`. `peter-merian` returns multiple matches, so the second line is the choice; if a query returns a single match, pipe `y` instead of a number. A network failure means the smoke test could not run — retry before assuming the build is broken. For a TUI smoke test, see the `test` skill.

## Optional: cross-compile

For another platform, set `GOOS`/`GOARCH`, e.g.:

```sh
GOOS=linux  GOARCH=amd64 go build -o next_depart_sbb-linux-amd64 .
GOOS=darwin GOARCH=arm64 go build -o next_depart_sbb-darwin-arm64 .
GOOS=windows GOARCH=amd64 go build -o next_depart_sbb.exe .
```

## Notes

- Dependencies are pinned in `go.mod`: standard library plus `github.com/rivo/tview` and `github.com/gdamore/tcell/v2` (for the TUI). Do not add other third-party dependencies.
- Code is split across `main.go`, `once.go`, `api.go`, `config.go`, `tui.go` — keep that layout (see `AGENTS.md`).
- Commit only source files; the binary and `.exe` are gitignored.
