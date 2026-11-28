---
name: Release next_depart_sbb
description: Version, cross-compile, tag, and publish a release of the next_depart_sbb CLI
---

# Release next_depart_sbb

## Preconditions

1. The working tree must be clean: `git status --porcelain` prints nothing.
2. Smoke tests pass — run the `test` skill first. A blocked network run is acceptable only if the user explicitly says so.
3. Confirm the version with the user before tagging: look at existing tags (`git tag --list`), then propose the next one (patch for fixes, minor for features).

## Release steps

1. Cross-compile the binaries:

   ```sh
   GOOS=linux   GOARCH=amd64 go build -o dist/next_depart_sbb-linux-amd64 .
   GOOS=darwin  GOARCH=arm64 go build -o dist/next_depart_sbb-darwin-arm64 .
   GOOS=windows GOARCH=amd64 go build -o dist/next_depart_sbb-windows-amd64.exe .
   ```

2. Spot-check one binary on the current platform by running test case 1 from the `test` skill against it.

3. Tag the release:

   ```sh
   git tag -a vX.Y.Z -m "next_depart_sbb vX.Y.Z"
   ```

4. Push the tag (ask the user first if the remote is not clearly theirs):

   ```sh
   git push origin vX.Y.Z
   ```

5. If the `gh` CLI is available and the user wants a GitHub release:

   ```sh
   gh release create vX.Y.Z dist/* --title "next_depart_sbb vX.Y.Z" --notes "..."
   ```

   Write release notes from `git log --oneline $(git describe --tags --abbrev=0 vX.Y.Z^ 2>/dev/null || echo HEAD~10)..vX.Y.Z` — keep them short and user-facing. If `gh` is missing, skip this step and say so.

## Notes

- The `dist/` directory is build output — never commit it.
- Never move or rewrite a tag that has already been pushed; cut a new patch release instead.
