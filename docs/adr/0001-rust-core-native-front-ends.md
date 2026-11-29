# 0001 A Rust core shared by a native front end per platform

- Status: accepted
- Date: 2026-11-29
- Deciders: the owner, Claude

## Context

Cardarang has to feel at home on Linux (GNOME), macOS, iOS and the web
([PRODUCT.md](../../PRODUCT.md) "Who it's for"). The owner rejected the existing apps mostly for
their UI, has unlimited time "as long as it fits perfectly on every platform", is fluent in Rust,
and has shipped Flutter apps. The logic (scheduling, storage, sync) is the same everywhere; the
look and the gestures are not.

## Options

1. One cross-platform UI (Flutter, or a web UI in Tauri/Electron): one UI to write, but it
   looks and behaves alike everywhere and never quite native.
2. A shared Rust core with a native UI per platform: GTK 4 + libadwaita on Linux, SwiftUI on
   macOS and iOS (through UniFFI), a web UI on the core compiled to WebAssembly.
3. Separate apps per platform with no shared code: every scheduler and sync bug written
   several times.

## Decision

Option 2. `cardarang-core` owns every rule (decks, cards, scheduling, storage, sync) and
does no I/O beyond its SQLite file; the transport of a sync sits behind a trait. Front ends
only draw and call the core. Linux comes first, then the web, then Apple.

## Consequences

- A rule fixed in the core is fixed everywhere; the core's tests cover all platforms.
- Every screen is written once per platform; that cost is accepted for the native feel.
- The core must stay free of platform crates so it builds for WebAssembly and iOS; whether
  SQLite in the browser is good enough is still to be checked.
