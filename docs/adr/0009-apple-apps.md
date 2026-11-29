# 0009 Apple apps: SwiftUI over the core through UniFFI, iPhone first

- Status: accepted; its "Data" rule superseded by [0010](0010-apple-collection-in-app-group.md)
- Date: 2026-11-29
- Deciders: the owner (native iPhone app now), Claude

## Context

The owner studies mostly on an iPhone 16e and wants a native app on it today; macOS (a MacBook
Pro M1) follows ([ADR 0001](0001-rust-core-native-front-ends.md)). Free signing (a personal
team, reinstall every 7 days) is acceptable at first, the paid developer program later. Apple
builds need Xcode on the Mac; this repository is also worked on from Linux.

## Options

1. Bindings by hand (a C ABI, Swift wrappers): full control, much glue to maintain.
2. **UniFFI** (Mozilla): generates the Swift bindings from annotated Rust; used in production
   by Firefox and others.
3. swift-bridge: similar, smaller community.

## Decision

- **Crate `cardarang-ffi`**: the core's API as UniFFI objects and records (proc macros, no UDL).
  The core itself carries no FFI annotations. `Collection` sits behind a `Mutex`, since UniFFI
  objects are shared between threads; Swift calls it off the main thread.
- **Build**: `apple/build-core.sh` compiles the static library for `aarch64-apple-ios`,
  `aarch64-apple-ios-sim` and `aarch64-apple-darwin`, packs an XCFramework and generates the
  Swift bindings; both are build outputs, not in git.
- **Project**: `apple/project.yml` (XcodeGen) describes the app; the `.xcodeproj` is generated,
  not in git. Bundle ID `my.w84.Cardarang`. SwiftUI, iOS 18 and later.
- **Data**: the collection and its `media/` folder live in the app's Application Support folder.
- **Signing**: a personal team until the paid program; the team id is a local setting, not in git.

## Consequences

- One `cargo` change in the core reaches Swift after `apple/build-core.sh`.
- Swift code is written and checked on the Mac (Claude Code there, or the owner in Xcode).
- Sync on the phone waits for the sync server; until then the phone has its own collection.
