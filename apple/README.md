# Cardarang for iPhone

The SwiftUI app ([ADR 0009](../docs/adr/0009-apple-apps.md)). For now it studies sample cards
written in Swift; the Rust core follows through `crates/cardarang-ffi`.

## Once per Mac

- Xcode, signed in under Xcode → Settings → Accounts (a personal team is enough).
- The tools:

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

From `apple/`. The `.xcodeproj` is generated from `project.yml`: run `xcodegen generate` again
after adding or removing files.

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
```

Or open `Cardarang.xcodeproj` in Xcode and press Run.

**Screenshots** without tapping (Debug builds, `Cardarang/Debug.swift`): `CARDARANG_OPEN=study`,
`CARDARANG_REVEAL=1`, `CARDARANG_DRAG=<points>`, passed to the simulator with a `SIMCTL_CHILD_`
prefix:

```sh
SIMCTL_CHILD_CARDARANG_OPEN=study xcrun simctl launch booted my.w84.Cardarang
xcrun simctl io booted screenshot study.png
```
