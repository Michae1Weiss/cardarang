# Cardarang for iPhone and Mac

The SwiftUI app over the Rust core ([ADR 0009](../docs/adr/0009-apple-apps.md)), and the same
code as a Mac app ([ADR 0012](../docs/adr/0012-mac-app-from-the-same-views.md)).
`build-core.sh` builds `crates/cardarang-ffi` into `build/core/CardarangCore.xcframework` and
generates its Swift bindings into `build/core/swift`; the app calls the core only through those.

## Once per Mac

- Xcode, signed in under Xcode → Settings → Accounts (a personal team is enough).
- Rust (rustup) and XcodeGen:

  ```sh
  brew install xcodegen
  rustup target add aarch64-apple-ios aarch64-apple-ios-sim aarch64-apple-darwin
  ```

- The signing team, in `apple/Local.xcconfig` (git ignores it). The team ID is the `OU` of the
  Apple Development certificate, or under Xcode → Settings → Accounts:

  ```sh
  echo 'DEVELOPMENT_TEAM = YOUR_TEAM_ID' > apple/Local.xcconfig
  ```

## Once per iPhone

Connect it by cable and trust the Mac; Settings → Privacy & Security → Developer Mode → on,
restart. After the first install: Settings → General → VPN & Device Management → trust the
developer. With a personal team the app must be reinstalled every 7 days.

## Build and run

From `apple/`. `xcodegen generate` writes the `.xcodeproj` and the entitlements from
`project.yml` and first runs `build-core.sh`, which takes a few minutes on a clean clone. Run it
again after adding or removing Swift files. Every Xcode build runs `build-core.sh` too, so a
change in `crates/` reaches the app.

```sh
xcodegen generate

# Simulator
xcodebuild -project Cardarang.xcodeproj -scheme Cardarang -derivedDataPath build \
  -destination 'platform=iOS Simulator,name=iPhone 16e' build
xcrun simctl install booted build/Build/Products/Debug-iphonesimulator/Cardarang.app
xcrun simctl launch booted my.w84.Cardarang

# iPhone (the UDID: xcrun devicectl list devices, then device info details)
xcodebuild -project Cardarang.xcodeproj -scheme Cardarang -derivedDataPath build \
  -destination 'platform=iOS,id=UDID' -allowProvisioningUpdates build
xcrun devicectl device install app --device UDID build/Build/Products/Debug-iphoneos/Cardarang.app

# Mac
xcodebuild -project Cardarang.xcodeproj -scheme CardarangMac -derivedDataPath build \
  -destination 'platform=macOS' build
open build/Build/Products/Debug/Cardarang.app
```

The debug switches below work on the Mac through `open -n --env NAME=value …`; there
`CARDARANG_OPEN` picks the sidebar item (`progress`, `trash`, `deck:<name>`, else Study).

Or open `Cardarang.xcodeproj` in Xcode and press Run.

## Targets

| Target | What |
|---|---|
| `Cardarang` | the app (`Cardarang/`) |
| `CardarangShare` | the share extension: shared text becomes a draft's front (`CardarangShare/`) |
| `CardarangControls` | the "New Draft" control for the lock screen and Control Center, which opens the app's capture sheet (`CardarangControls/`) |
| `CardarangMac` | the Mac app from `Cardarang/`: `MacRoot.swift` is its window, `Platform.swift` what differs below the views |

`Shared/` holds what the app and the extensions share: the App Group, the last deck used (App
Group `UserDefaults`, key `lastDeck`), the capture form and the "New Draft" intent. "Add Draft"
(`Cardarang/DraftIntents.swift`) asks for a front in Shortcuts, Siri or on the Action button and
saves it without opening the app. A new extension's bundle ID needs Xcode signed in once to
create its profile.

## App icon

`tools/draw-icon.swift` draws it; after changing the drawing:

```sh
swift tools/draw-icon.swift Cardarang/Assets.xcassets/AppIcon.appiconset/icon.png
```

## Data

The collection is `Library/Application Support/collection.sqlite` in the App Group container
`group.my.w84.Cardarang`, shared with the extensions. In the simulator:

```sh
xcrun simctl get_app_container booted my.w84.Cardarang groups
```

## Debug switches

Debug builds read these environment variables (`Cardarang/Debug.swift`), passed to the
simulator with a `SIMCTL_CHILD_` prefix and to the iPhone with `--environment-variables`:

| Variable | Effect |
|---|---|
| `CARDARANG_SEED=1` | fills a collection without decks with the sample decks |
| `CARDARANG_SEED=replace` | deletes every deck, then seeds the sample decks |
| `CARDARANG_DATA=<path>` | opens that collection instead of the App Group's |
| `CARDARANG_OPEN=study` | starts in a session |
| `CARDARANG_OPEN=capture` | starts with the capture sheet |
| `CARDARANG_OPEN=trash` | starts on Recently Deleted |
| `CARDARANG_OPEN=deck:<name>` | starts on that deck's page |
| `CARDARANG_EDIT=<front>` | with `deck:`, edits that card's back, its first picture selected |
| `CARDARANG_REVEAL=1` | uncovers the first card |
| `CARDARANG_DRAG=<points>` | holds the first card dragged that far, negative to the left |

```sh
SIMCTL_CHILD_CARDARANG_SEED=1 xcrun simctl launch booted my.w84.Cardarang
SIMCTL_CHILD_CARDARANG_OPEN=study xcrun simctl launch booted my.w84.Cardarang
xcrun simctl io booted screenshot study.png

xcrun devicectl device process launch --device UDID \
  --environment-variables '{"CARDARANG_SEED":"1"}' my.w84.Cardarang
```
