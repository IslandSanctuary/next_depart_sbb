# AGENTS.md — iOS and watchOS apps

SwiftUI host apps and WidgetKit extensions that show the next departures from a
Swiss station. They are a port of the Go CLI in the parent directory: same data
source, same countdown and recovery behavior, adapted to the platform.

The design contract and milestone roadmap live in
`../docs-ios-widgets-plan.md`. Read it before changing behavior; the root
`../AGENTS.md` describes the CLI whose behavior is being mirrored.

## Project generation

`project.yml` is the source of truth. It is an [XcodeGen](https://github.com/yonaskolb/XcodeGen)
manifest; the `.xcodeproj` does not exist in the repository.

```sh
brew install xcodegen     # once per machine; the manifest needs >= 2.49.0
xcodegen generate         # run from this directory
```

Building needs Xcode 16 or newer: XcodeGen's default `xcode16_0` project format
(`objectVersion = 77`) cannot be opened by older releases.

Regenerate after **any** change to `project.yml` and after adding or renaming
source files — XcodeGen globs the source directories, so a new file is invisible
to the build until the project is regenerated. Never edit the generated project;
never commit it, the generated `**/Info.plist` and `**/*.entitlements` files, or
`ios/build/`.

## Targets

| Target | Kind | Bundle ID | Deployment |
|---|---|---|---|
| `SharedKit` | framework, iOS + watchOS | `com.islandsanctuary.SharedKit` | iOS 17 / watchOS 10 |
| `NextDepart` | iOS SwiftUI app | `com.islandsanctuary.NextDepart` | iOS 17 |
| `NextDepartWidgets` | iOS widget extension | `com.islandsanctuary.NextDepart.Widgets` | iOS 17 |
| `NextDepartWatch` | watchOS SwiftUI app (standalone) | `com.islandsanctuary.NextDepart.watchkitapp` | watchOS 10 |
| `NextDepartWatchWidgets` | watchOS widget extension | `com.islandsanctuary.NextDepart.watchkitapp.Widgets` | watchOS 10 |
| `SharedKitTests` | iOS unit tests | `com.islandsanctuary.SharedKitTests` | iOS 17 |

Schemes: `NextDepart` (builds the app + widget, runs `SharedKitTests`),
`NextDepartWatch`, and `SharedKit` (tests with coverage). The widget extensions
have no shared scheme of their own — build them through their host app's scheme.

Source layout, all inside `ios/`:

```text
Shared/        → SharedKit: API client, models, logic, App Intents, cache,
                 saved stations, App Group constants
App/           → NextDepart: station management, preview board, About, deep links
Widget/        → NextDepartWidgets: timeline provider + family views
WatchApp/      → NextDepartWatch: minimal host app
WatchWidget/   → NextDepartWatchWidgets: accessory-family views
SharedTests/   → SharedKitTests: URLProtocol-stub and logic tests
```

## Build & test

Every command runs from `ios/` and puts build output in `build/DerivedData/`
(gitignored):

```sh
# Build the iOS app and its widget
xcodebuild build -project NextDepart.xcodeproj -scheme NextDepart \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build/DerivedData

# Build the watchOS app and its widget
xcodebuild build -project NextDepart.xcodeproj -scheme NextDepartWatch \
  -destination 'generic/platform=watchOS Simulator' -derivedDataPath build/DerivedData

# Unit tests (boots a simulator; select it by UDID — device names repeat across runtimes)
UDID=$(xcrun simctl list devices available -j \
  | jq -r '[.devices | to_entries[]
            | select(.key | startswith("com.apple.CoreSimulator.SimRuntime.iOS"))
            | .value[] | select(.name | startswith("iPhone"))]
           | sort_by(.state != "Booted") | .[0].udid')
xcodebuild test -project NextDepart.xcodeproj -scheme SharedKit \
  -destination "platform=iOS Simulator,id=$UDID" -derivedDataPath build/DerivedData
```

Add `-quiet` to keep output small when running as an agent; failures still print
`error:` lines and exit non-zero. Note that `-quiet` also suppresses the
`** TEST SUCCEEDED **` line — the exit code and the `xcresult` bundle
(`xcrun xcresulttool get test-results summary --path <bundle>`) are the source of
truth for test results. Simulator builds need no code signing; device builds need
a development team.

The `ios-build`, `ios-test`, and `ios-run` skills wrap these commands — prefer
them over retyping the invocations.

## Conventions

- **Language**: Swift 5 language mode (`SWIFT_VERSION` 5.0), deployment targets
  iOS 17 / watchOS 10. Do not raise a deployment target to use a convenience API
  without updating both `project.yml` and this file.
- **Dependencies**: Apple frameworks only (`SwiftUI`, `WidgetKit`, `AppIntents`,
  `Foundation`, `Observation`). No SwiftPM packages, no CocoaPods — the CLI
  equivalent of "standard library plus tview".
- **Networking contract** (mirror of `../api.go`): 15 s timeout per attempt,
  three attempts with 500 ms / 1 s backoff on network and 5xx errors, no retry on
  4xx or malformed JSON. `URLSession` + `Codable` only.
- **Time handling**: `departureTimestamp` is Unix seconds; `departure` and
  `prognosis.departure` use the `+0100`-style offset, decoded with
  `yyyy-MM-dd'T'HH:mm:ssXX` (the Swift twin of Go's
  `2006-01-02T15:04:05-0700`). Prefer real-time time, then the scheduled
  timestamp. Past departures render as "now" in widgets, not the CLI's 🚆.
- **Line labels**: keep the `lineLabel` behavior (tram "10", S-Bahn "S3",
  leading-zero trim, name fallback) identical to the Go helper; it is covered by
  table-driven tests.
- **Recovery**: a failed fetch must keep the last good rows on screen, add a `⚠`
  marker and the error text, and retry on the next timeline reload. Never
  replace good data with an error state. Watch accessory families show the
  marker (rectangular also the error text); the other layouts have no room for
  a full error line.
- **Widgets**: one fetch per timeline reload, countdowns show whole minutes
  rounded to the nearest minute (`2:14` → `2'`, `2:33` → `3'`) and are refreshed
  by a timeline entry at every rounding flip, so no seconds are shown.
  `containerBackground` provides the widget surface, with real
  placeholder/redacted states. Timeline reload budget is roughly every 15–30
  minutes — do not try to poll faster. The intent, `DeparturesEntry`, and
  `DeparturesProvider` live in `Shared/DeparturesWidgetSupport.swift`, so the iOS
  and watchOS extensions share one fetch, cache, and recovery path; only the
  family views and widget declarations are per-platform.
- **App Intents metadata is per bundle**: because the widget configuration
  intent and `StationEntity` live in `SharedKit`, every widget bundle conforms
  to `AppIntentsPackage` and lists `SharedKitAppIntentsPackage` in
  `includedPackages`. Xcode then writes `Metadata.appintents/extract.packagedata`
  into the extension. Without that re-export iOS treats the widget as
  non-configurable (no "Edit Widget" in the long-press menu) and watchOS does
  not register the complication. Put the conformance on the `@main` bundle type
  so it survives dead-code stripping; check the built `.appex` for
  `Metadata.appintents/extract.packagedata` after changing widget targets.
- **watchOS bundles are flat**: a watch app's only rpath is `@executable_path`,
  so frameworks embed into the bundle root (`copy: {destination: wrapper}` in
  `project.yml`). Copying into `Frameworks/` makes the app abort at launch with
  `Library not loaded: @rpath/SharedKit.framework/SharedKit`.
- **Access control**: `SharedKit` types and members consumed by the apps and
  extensions need an explicit `public`.
- **Shared storage**: the saved station list (`SavedStationsStore`), the entity
  cache (`StationEntityCache`), and the widget departure snapshots
  (`DeparturesStore`) all default to `AppGroup.sharedDefaults()`, backed by
  `group.com.islandsanctuary.NextDepart` in every target's entitlements. The app
  must write through those stores so widgets see changes. Each read decodes from
  defaults rather than caching, and corrupt data is ignored instead of crashing.
  iOS and watchOS use separate containers (the watch is standalone), so widget
  suggestions on watchOS fall back to names that widget resolved itself.
- **Host app**: the iOS app owns station management (debounced locations search,
  add/delete, immediate persistence), a preview board with the same
  fetch/recovery contract as the widgets plus a 60 s local refresh, and stores
  stations in the App Group so they become the widget configuration
  suggestions. Regenerate the project when adding app files.
- **Testing**: unit tests stub the network with a custom `URLProtocol` and
  bundled fixtures. Never call the live API from a test.
- **No force unwraps** outside test code, and no `try!` on decoding or file I/O.

## Definition of done

`ios-build` passes (both app schemes and the test suite) and `ios-test` shows no
failures. Run the `ios-reviewer` subagent on the diff before committing, and
`ios-qa` on the built products after a behavior change.
