---
name: Build next_depart_sbb
description: Build the next_depart_sbb Go CLI into a binary, including vet/format checks and a smoke test
---

# Build next_depart_sbb

## Steps

1. Before building, make sure the code is clean:

   ```sh
   go vet ./...
   go fmt ./...
   ```

   Fix any vet findings before continuing; `go fmt` rewrites files in place.

2. Build the binary from the project root:

   ```sh
   go build -o next_depart_sbb .
   ```

   The output binary is `next_depart_sbb` in the project root (already gitignored).

3. Smoke-test the fresh binary by piping a station name and the matching selection:

   ```sh
   printf 'peter-merian\n1\n' | ./next_depart_sbb
   ```

   Expect five departure lines like `10 Dornach, Bahnhof 5'`. `peter-merian` returns multiple matches, so the second line is the choice; if a query returns a single match, pipe `y` instead of a number. A network failure means the smoke test could not run — retry before assuming the build is broken.

## Optional: cross-compile

For another platform, set `GOOS`/`GOARCH`, e.g.:

```sh
GOOS=linux  GOARCH=amd64 go build -o next_depart_sbb-linux-amd64 .
GOOS=darwin GOARCH=arm64 go build -o next_depart_sbb-darwin-arm64 .
GOOS=windows GOARCH=amd64 go build -o next_depart_sbb.exe .
```

## Notes

- The project uses only the Go standard library — never run `go get` to add dependencies.
- All code lives in `main.go`; keep it that way unless the user asks otherwise.
- Commit only source files; the binary and `.exe` are gitignored.
