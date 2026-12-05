# iOS + watchOS departure widgets for next_depart_sbb

Status: milestone 6 (iOS host app) complete — the app manages saved stations
(search/add/delete), previews a live departure board, links widgets into that
board, and stores everything in the App Group container the widget extensions
read. Next up is polish: asset catalog, README, and an optional CI build job.
Companion to PR #5's Go TUI work; all Swift code lands in `ios/` — no Go files
move or change. Project instructions, agents, and skills for the iOS work live in
`ios/AGENTS.md` and `.opencode/`.

## Confirmed decisions

- **Location**: same repo, `ios/` directory (monorepo; one README documents
  CLI and widgets).
- **Project tooling**: XcodeGen — checked-in `project.yml`, generated
  `.xcodeproj` is gitignored.
- **Scope**: both platforms in the first milestone — iOS widget extension and
  watchOS widget extension, each with a minimal host app, sharing one codebase.
- **Station picking**: live search in the widget configuration via App Intents
  (`StationEntityQuery` hitting the locations endpoint); suggestions default
  to stations saved in the host app (shared via App Group).

## Layout

```
ios/
  project.yml                      # XcodeGen manifest: app targets, widget
                                   #   extension targets, shared framework, test target
  Shared/                          # framework embedded in all targets
    SBBAPI.swift                   # locations + stationboard client
    Models.swift                   # Codable ports of stationMatch/departure/stop/prognosis
    DepartureLogic.swift           # ports of lineLabel, departureTime precedence, countdown
    StationEntity.swift            # App Intent entity + EntityQuery (live search)
    DeparturesStore.swift          # per-station last-good-data cache (stale/⚠ recovery)
    DeparturesWidgetSupport.swift  # shared intent, timeline entry, and provider
    DeepLink.swift                 # widget → app station URL contract
    Support/                       # Info.plist settings, App Group constants
  App/                             # NextDepart — iOS host app
    AppModel.swift                 # saved stations, navigation, deep links
    StationListView.swift          # saved stations, add/delete, empty state
    AddStationView.swift           # debounced locations search sheet
    BoardView.swift                # live preview board, deep-link target
    AboutView.swift                # data credits and widget help
  Widget/                          # NextDepartWidgets — iOS widget extension
    DeparturesWidgetBundle.swift
    DeparturesWidget.swift         # iOS widget declaration + supported families
    WidgetViews.swift              # small/medium/large views + placeholders
  WatchApp/                        # NextDepartWatch — minimal watchOS host app
  WatchWidget/                     # NextDepartWatchWidgets — watchOS widget extension
    NextDepartWatchWidgets.swift   # watch widget declaration + supported families
    AccessoryViews.swift           # circular/rectangular/inline/corner views
  SharedTests/                     # unit test target
    SBBAPI+Logic tests             # URLProtocol stubs (httptest analogue), API fixtures
```

## Targets (XcodeGen)

| Target | Platform | Type |
|--------|----------|------|
| `NextDepart` | iOS 17+ | SwiftUI app |
| `NextDepartWidgets` | iOS 17+ | WidgetKit extension embedded in the app |
| `NextDepartWatch` | watchOS 10+ | minimal SwiftUI app (standalone-capable) |
| `NextDepartWatchWidgets` | watchOS 10+ | WidgetKit extension embedded in the watch app |
| `SharedKit` | iOS + watchOS | framework with the data layer |
| `SharedKitTests` | iOS | unit tests |

## Design decisions

### Data layer (SharedKit)

- Endpoints ported from `api.go`: `locations?query=<name>&type=station` and
  `stationboard?station=<id>&limit=10`.
- Networking contract mirrors the Go client: 15 s timeout per attempt, three
  attempts with 500 ms / 1 s backoff on network and 5xx errors, no retry on
  4xx or malformed JSON. `URLSession` + `Codable`, no third-party deps.
- Codable structs match the JSON exactly; `departureTimestamp` is Unix seconds,
  `departure`/`prognosis.departure` use the `+0100`-style offset — custom
  decoder format `yyyy-MM-dd'T'HH:mm:ssXX` (Swift twin of Go's
  `2006-01-02T15:04:05-0700`).
- Port `departureTime` precedence: prognosis → `departureTimestamp` → scheduled.
- Port `lineLabel` (tram "10", S-Bahn "S3", leading-zero trim, name fallback)
  and countdown formatting, with table-driven unit tests.

### Widget

- **Timeline strategy**: one fetch per timeline reload (limit ~10), then one
  entry per future departure boundary from that same fetch so the small family
  advances to the next service. Countdowns show whole minutes rounded to the
  nearest minute (`2:14` → `2'`, `2:33` → `3'`), so the timeline also carries an
  entry at every minute flip; no seconds are shown and no extra network request
  is needed. The timeline re-arms after the last departure passes or ~30 min.
  Works within WidgetKit's refresh budget (~15–30 min cadence) instead of
  fighting it.
- **Configuration**: `StationEntity` + `DeparturesWidgetIntent` with an
  `@Parameter`; `entities(matching:)` performs the live locations search.
  Resolved stations are cached in the shared App Group container so identifiers
  can be restored without a request, including after a relaunch. Configuration
  suggestions come from the stations saved in the iOS host app; the standalone
  watch app has no saved list, so watch widgets suggest the names they resolved
  during earlier searches instead. The intent lives in `SharedKit`, so each
  widget bundle declares an `AppIntentsPackage` that includes
  `SharedKitAppIntentsPackage`; this re-exports the metadata that iOS and
  watchOS need to offer "Edit Widget" and the complication.
- **Recovery parity with the TUI**: a failed fetch keeps the last good rows +
  `⚠` marker and error line, retried on the next reload — same contract as
  `tui.go`. Accessory families keep the rows and the warning marker; the
  rectangular layout also shows the error text, while circular/inline/corner
  only have room for the marker. `DeparturesStore` keeps the snapshots in the
  App Group container so the host app's preview board and the widget extensions
  share the same last good data.
- **Families**:
  - iOS small: next departure, big live countdown
  - iOS medium: 4 rows; iOS large: 8 rows
  - watchOS accessory circular: minutes gauge; rectangular: 2–3 rows;
    inline: next departure; corner
- **Deep link**: `widgetURL` opens the app focused on that station's board on
  iOS. The watch app is a minimal widget host with no station board, so watch
  widgets launch it without navigating yet. If the linked station is not saved,
  the board still opens and resolves the name from the shared entity cache.
- **Empty states**: "No departures", unconfigured hint, station-picker prompt.

### Adaptations from the CLI spec

- Past departures display "now" rather than the 🚆 emoji (widget convention).
- Refresh cadence is budget-driven (~15–30 min), not the TUI's 60 s.
- One station per widget instance; a multi-station "board" widget is a
  possible follow-up.

### Host apps

- **iOS**: station management (search/add/delete, persisted via App Group so
  widgets can suggest them), preview board view with the same fetch/recovery
  contract as the widgets and a 60 s local refresh, about page crediting
  transport.opendata.ch / opentransportdata.swiss.
- **watchOS**: minimal shell to host the widget extension (not a full app).

## Assumptions

- Deployment targets iOS 17 / watchOS 10 (App Intents widget configuration).
- Bundle IDs under `com.islandsanctuary.…`; simulator builds need no signing,
  device builds need a team ID.
- App Group `group.com.islandsanctuary.NextDepart` is declared in every target's
  entitlements; it holds the saved station list, the entity cache, and the
  departure snapshots. The iOS app + widget share one container and the watch
  app + widget share another; the watch is standalone, so stations do not sync
  between phone and watch.
- Branch from `main` (independent of open PR #5 — `ios/` touches no Go code).
- `xcodegen` installed via Homebrew; Xcode 16+ for building (XcodeGen's default
  `xcode16_0` project format cannot be opened by older releases).
- watchOS app bundles are flat: their only rpath is `@executable_path`, so
  `SharedKit` embeds into the bundle root (`copy: {destination: wrapper}` in
  `project.yml`). Copying it into `Frameworks/` crashes the app at launch.

## Milestones

Each milestone is its own commit; the repo stays buildable after every step
(same discipline as the TUI roadmap):

1. **Scaffold** — `ios/` + `project.yml`; all targets build on simulators via
   `xcodebuild`; `.gitignore` entries for generated project and build output.
2. **SharedKit** — API client, models, logic ports, URLProtocol-stub tests
   (retry matrix, decoding fixtures, lineLabel/countdown tables).
3. **Station entity** — App Intents entity + live search query + tests.
4. **iOS widget** — timeline provider, three families, stale recovery,
   deep link.
5. **watchOS** — accessory-family widget + minimal watch host app.
6. **iOS host app** — station management + preview board + App Group storage.
   *Done.*
7. **Polish** — asset catalog, placeholder/redacted previews, README section
   (build steps, screenshots), optional GitHub Actions macOS build job.

## Verification per milestone

- `xcodebuild build` for every target on simulator destinations.
- `xcodebuild test` for SharedKitTests.
- Widget manual check in simulator (Gallery + desktop), watch check in watch
  simulator.
- Final pass: parity review against `AGENTS.md` behaviors (recovery, precedence,
  line labels) adapted as noted above.
