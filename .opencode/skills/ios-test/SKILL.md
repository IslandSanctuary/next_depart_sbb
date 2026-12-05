---
name: Test NextDepart iOS
description: Smoke-test procedure for the built iOS and watchOS apps and widgets in simulators
---

# Test NextDepart iOS

Run every command in this skill from `ios/` (the sibling `ios-build` skill uses
the same working directory). Build first with `ios-build` — generate, build both
apps, run the unit tests; this skill covers what a build cannot prove: that the
products launch and behave.

```sh
# Resolve simulators by UDID: several runtimes register identically named devices.
UDID=$(xcrun simctl list devices available -j \
  | jq -r '[.devices | to_entries[]
            | select(.key | startswith("com.apple.CoreSimulator.SimRuntime.iOS"))
            | .value[] | select(.name | startswith("iPhone"))]
           | sort_by(.state != "Booted") | .[0].udid')
WUDID=$(xcrun simctl list devices available -j \
  | jq -r '[.devices | to_entries[]
            | select(.key | startswith("com.apple.CoreSimulator.SimRuntime.watchOS"))
            | .value[] | select(.name | startswith("Apple Watch"))]
           | sort_by(.state != "Booted") | .[0].udid')
xcrun simctl bootstatus "$UDID" -b
xcrun simctl bootstatus "$WUDID" -b
```

Products after a build:

- iOS app: `build/DerivedData/Build/Products/Debug-iphonesimulator/NextDepart.app`
- watchOS app: `build/DerivedData/Build/Products/Debug-watchsimulator/NextDepartWatch.app`

## Case 1 — Project regenerates cleanly

```sh
command -v xcodegen || { echo "xcodegen missing: brew install xcodegen"; }
git status --porcelain            # record the starting state
rm -rf NextDepart.xcodeproj
xcodegen generate
git status --porcelain            # must match the recorded state
git ls-files -- '*.xcodeproj' 'build' '*/Info.plist'   # must print nothing
```

**Pass:** generation succeeds, `git status` before and after is identical (no new
untracked or modified files), and `git ls-files` prints nothing — generated
project, `Info.plist`, and build output stay untracked. Check for `xcodegen`
before deleting the project, so a missing tool does not leave the tree without a
generated project.

## Case 2 — Builds and unit tests

Run the `ios-build` skill.

**Pass:** both `xcodebuild build` runs exit 0, and the `SharedKit` test run exits
0 with an `xcresult` summary of `result: "Passed"`, `failedTests: 0` and a
non-zero `totalTestCount` (a test target that silently runs nothing is a fail).

## Case 3 — iOS app launches and stays up

```sh
xcrun simctl uninstall "$UDID" com.islandsanctuary.NextDepart 2>/dev/null || true
xcrun simctl install "$UDID" build/DerivedData/Build/Products/Debug-iphonesimulator/NextDepart.app
xcrun simctl launch "$UDID" com.islandsanctuary.NextDepart
sleep 3
xcrun simctl spawn "$UDID" launchctl list | awk -F'\t' \
  -v app=com.islandsanctuary.NextDepart \
  '$1 ~ /^[0-9]+$/ && $2 == 0 && index($3, "UIKitApplication:" app "[") { found = 1 }
   END { exit !found }'
echo "alive exit=$?"
xcrun simctl io "$UDID" screenshot build/qa-iphone.png
```

The `awk` check requires a numeric PID in column 1, status `0` in column 2, and
the exact `UIKitApplication:<bundle-id>[` label in column 3. Matching the
trailing `[` matters: a plain substring grep would also match the widget
extension (`…NextDepart.Widgets`), so a crashed host app could look alive.

**Pass:** `simctl launch` prints a PID and exits 0, **and** `alive exit=0`. A
missing entry, a `-` PID, a non-zero status, or a `simctl launch` error means it
crashed — check `~/Library/Logs/DiagnosticReports/` for a `NextDepart-*.ips` and
quote the `termination` reason. The screenshot must show the app's own UI, not
the springboard.

## Case 4 — iOS widget extension is embedded

```sh
ls build/DerivedData/Build/Products/Debug-iphonesimulator/NextDepart.app/PlugIns/
```

**Pass:** `NextDepartWidgets.appex` is present.

Also confirm the configuration intent metadata was re-exported from `SharedKit`
(without it the widget has no "Edit Widget" action):

```sh
APPEX=build/DerivedData/Build/Products/Debug-iphonesimulator/NextDepart.app/PlugIns/NextDepartWidgets.appex
test -s "$APPEX/Metadata.appintents/extract.packagedata"
grep -q "SharedKit" "$APPEX/Metadata.appintents/extract.packagedata"
```

**Pass:** both commands exit 0.

## Case 5 — watchOS app launches and stays up

This is the regression guard for the flat watch bundle layout: a framework copied
into `Frameworks/` makes the app abort with `Library not loaded:
@rpath/SharedKit.framework/SharedKit`.

```sh
xcrun simctl uninstall "$WUDID" com.islandsanctuary.NextDepart.watchkitapp 2>/dev/null || true
xcrun simctl install "$WUDID" build/DerivedData/Build/Products/Debug-watchsimulator/NextDepartWatch.app
xcrun simctl launch "$WUDID" com.islandsanctuary.NextDepart.watchkitapp
sleep 3
xcrun simctl spawn "$WUDID" launchctl list | awk -F'\t' \
  -v app=com.islandsanctuary.NextDepart.watchkitapp \
  '$1 ~ /^[0-9]+$/ && $2 == 0 && index($3, "UIKitApplication:" app "[") { found = 1 }
   END { exit !found }'
echo "alive exit=$?"
xcrun simctl io "$WUDID" screenshot build/qa-watch.png
```

**Pass:** same criteria as case 3 (`alive exit=0`, screenshot shows the watch
app), on the watch simulator. Also confirm the framework sits in the bundle root,
not in a `Frameworks` directory:

```sh
ls build/DerivedData/Build/Products/Debug-watchsimulator/NextDepartWatch.app/
```

## Case 6 — watchOS widget extension is embedded

```sh
ls build/DerivedData/Build/Products/Debug-watchsimulator/NextDepartWatch.app/PlugIns/
```

**Pass:** `NextDepartWatchWidgets.appex` is present. Also confirm the
configuration metadata was re-exported from `SharedKit`, otherwise watchOS does
not offer the complication:

```sh
APPEX=build/DerivedData/Build/Products/Debug-watchsimulator/NextDepartWatch.app/PlugIns/NextDepartWatchWidgets.appex
test -s "$APPEX/Metadata.appintents/extract.packagedata"
grep -q "SharedKit" "$APPEX/Metadata.appintents/extract.packagedata"
xcrun simctl spawn "$WUDID" log show --last 2m --style compact \
  --predicate 'process == "chronod"' 2>/dev/null \
  | grep -q "NextDepart.watchkitapp"
```

**Pass:** the metadata commands exit 0 and `chronod` has registered the widget
(the log mentions the app bundle and its accessory families).

## Case 7 — Live data parity (once the board renders departures)

Only applicable after the data layer and the board views land. Run the app or
widget with a station configured, then compare against the API:

```sh
curl -s "https://transport.opendata.ch/v1/stationboard?station=8588071&limit=5" | head -c 2000
```

**Pass:** the shown departures, destinations, and countdowns agree with the API
within ±1 minute, real-time delays included. If the network or API is
unavailable, report *blocked* with the error.

## Case 8 — Stale-data recovery (⚠)

Best covered by unit tests (`DeparturesStore` keeps its last good rows and the
error text). If the app exposes a board, a manual variant is to disable the
Mac's network, wait for a refresh, and confirm the last rows stay visible with a
`⚠` marker and an error line.

**Pass:** last good data survives, the marker appears, and the next successful
reload clears it. Otherwise report *manual* — do not mark it passed.

## Case 9 — Manual-only platform checks

`simctl` cannot drive these; report them as *manual* and describe what you did:

- adding the widget from the widget gallery and configuring a station;
- deep link from the widget into the app (`widgetURL`);
- placeholder and redacted (`.redacted(reason: .placeholder)`) states.

## Reporting

Summarize as a table — case, pass/fail/blocked/manual, and for failures the exact
command, observed output, and expected output. Keep the screenshots in
`ios/build/` as evidence and reference their paths. Do not fix failures; report
them.
