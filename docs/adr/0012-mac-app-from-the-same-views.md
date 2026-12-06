# 0012 The Mac app: a second target of the same SwiftUI code, laid out as a Mac app

- Status: accepted
- Date: 2026-12-06
- Deciders: the owner (Mac app before sync), Claude

## Context

The owner writes and explains cards at the desk on a MacBook ([PRODUCT.md](../../PRODUCT.md));
the iPhone app exists ([ADR 0009](0009-apple-apps.md)) and its pages (deck page, session,
Progress, search, Recently Deleted) are what the Mac needs too. The Rust core already builds for
`aarch64-apple-darwin` into the same XCFramework.

## Options

1. **Mac Catalyst** or "Designed for iPad": the iPhone app as it is, with iPhone controls and
   iPhone navigation on a Mac.
2. **A native macOS target from the same Swift files**: shared pages, a Mac window around them.
3. A separate AppKit or SwiftUI app: the most Mac-like, twice the code.

## Decision

Option 2.

- `CardarangMac` in `apple/project.yml` compiles `Cardarang/` with `Shared/AppGroup.swift`,
  `CaptureForm.swift` and `CaptureIntent.swift`; no extensions yet. macOS 26 and later, for
  Liquid Glass and the toolbar APIs the pages use.
- What differs below the views lives in `Cardarang/Platform.swift`: ending typing, haptics
  (none on a Mac), the colours of grouped pages, toolbar placements, title modes. The few iOS-only
  spots left (edit mode in Recently Deleted, the audio session, the swipe-back blocker, picture
  views) carry `#if os(...)` where they are.
- The window is the Mac's own (`Cardarang/MacRoot.swift`), after Reminders and Notes: a sidebar
  with Study, Progress, the decks and Recently Deleted, the chosen page on the right, search in
  the sidebar's toolbar. The iPhone keeps its home and navigation stack.
- Data: the App Group container as on the iPhone (`~/Library/Group Containers/`), a separate
  collection until sync exists.

## Consequences

- A change to a page shows on both, so it is built and checked on both (`apple/README.md`).
- The Mac app holds its own collection until the sync server
  ([ADR 0003](0003-offline-first-sync.md)) connects the devices.
- Mac-only habits (menu commands, keyboard shortcuts beyond the session's, several windows)
  come as the owner uses it.
