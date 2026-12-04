---
name: Build NextDepart iOS
description: Generate the XcodeGen project, build the iOS and watchOS apps with their widget extensions, and run the unit tests
---

# Build NextDepart iOS

Run every command in this skill from `ios/` — it uses paths relative to that
directory and never changes directory itself. Build output goes to
`build/DerivedData/`, which is gitignored.

## 1. Check prerequisites

```sh
xcodebuild -version
command -v xcodegen
```

Xcode 16 or newer is required: XcodeGen 2.49 defaults to the `xcode16_0` project
format (`objectVersion = 77`), which older Xcode releases cannot open.
`project.yml` needs XcodeGen 2.49.0 or newer — it declares that minimum itself.

**If `xcodegen` is missing, stop here.** Do not install system software as part
of a build. Report that it is missing and ask the user to run:

```sh
brew install xcodegen
```

## 2. Generate the project

The `.xcodeproj` is not checked in, so it must be generated — and regenerated
after any change to `project.yml` or after adding/renaming source files, because
XcodeGen resolves source globs at generation time:

```sh
xcodegen generate
```

A warning such as `Unknown key "..." in targets.X` means a typo in `project.yml`;
fix it rather than ignoring it.

## 3. Build both apps

Add `-quiet` to keep the log readable. It suppresses the success banner, so treat
the exit code as authoritative: success prints nothing, failure prints `error:`
lines and exits non-zero. Never infer success from the absence of a banner.

```sh
# iOS app + NextDepartWidgets extension
xcodebuild build -quiet -project NextDepart.xcodeproj -scheme NextDepart \
  -destination 'generic/platform=iOS Simulator' -derivedDataPath build/DerivedData

# watchOS app + NextDepartWatchWidgets extension
xcodebuild build -quiet -project NextDepart.xcodeproj -scheme NextDepartWatch \
  -destination 'generic/platform=watchOS Simulator' -derivedDataPath build/DerivedData
```

`generic/platform=…` builds without booting a simulator — use it for compile
checks. To verify launch behavior, use the `ios-test` skill.

## 4. Run the unit tests

The destination must be a concrete simulator, so pick a booted iPhone if there is
one and fall back to the first available iPhone (several runtimes often register
devices with the same name, so select by UDID):

```sh
rm -rf build/TestResults.xcresult      # xcodebuild refuses to overwrite a bundle
UDID=$(xcrun simctl list devices available -j \
  | jq -r '[.devices | to_entries[]
            | select(.key | startswith("com.apple.CoreSimulator.SimRuntime.iOS"))
            | .value[] | select(.name | startswith("iPhone"))]
           | sort_by(.state != "Booted") | .[0].udid')

xcodebuild test -quiet -project NextDepart.xcodeproj -scheme SharedKit \
  -destination "platform=iOS Simulator,id=$UDID" \
  -derivedDataPath build/DerivedData \
  -resultBundlePath build/TestResults.xcresult
```

Deleting the bundle first matters: a stale one would hide the result of this run.

A passing run exits 0. `-quiet` suppresses the `** TEST SUCCEEDED **` summary
line, so read the counts from the result bundle — but only after a zero exit:

```sh
xcrun xcresulttool get test-results summary --path build/TestResults.xcresult \
  | jq '{result, totalTestCount, passedTests, failedTests}'
```

Pass requires `result: "Passed"`, `failedTests: 0`, **and** `totalTestCount > 0`
— a green run that executed no tests is a failure. Drop `-quiet` from the
`xcodebuild test` command when you want the per-test lines in the log. The
`SharedKit` scheme gathers coverage data.

## 5. Optional: formatting

SwiftFormat and SwiftLint are not project dependencies and are not installed by
default. If the user has them, this is the closest equivalent of `go fmt`/`go vet`:

```sh
command -v swiftformat && swiftformat . --exclude build
command -v swiftlint  && swiftlint --quiet
```

Do not add either as a required build step without asking.

## Reporting

Report, in order: generation result, the two build results, the test result with
the executed test count, and any warnings worth acting on. Quote the `error:`
lines for failures — a bare "BUILD FAILED" is not actionable.
