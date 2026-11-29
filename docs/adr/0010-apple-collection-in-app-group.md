# 0010 On Apple devices the collection lives in an App Group container

- Status: accepted
- Date: 2026-11-29
- Deciders: the owner (asked Claude to choose), Claude

## Context

[ADR 0009](0009-apple-apps.md) put the collection in the app's Application Support folder.
Capturing a draft from the share sheet or the lock screen ([PRODUCT.md](../../PRODUCT.md) 4.2),
and widgets later, run as app extensions: separate processes that cannot reach the app's own
container. Only an App Group container is shared between an app and its extensions. The owner's
personal team can sign an App Group (checked with a device build on 2026-11-29).

iOS terminates a suspended app that still holds a file lock in a shared container (exception
code `0xdead10cc`); SQLite in WAL mode holds a lock for as long as a connection is open.

## Options

1. **App Group container**: the app and its extensions open the same file; the app must close
   the collection before it is suspended.
2. Application Support, with extensions handing drafts to the app (a queue file in a group
   container, imported at the next launch): two stores and an import step, and a draft is not
   in the collection until the app runs.
3. Application Support now, moving to an App Group when capture is built: moves the owner's data
   on the device later, for nothing gained now.

## Decision

- The collection and its `media/` folder live in `Library/Application Support/` inside the App
  Group container `group.my.w84.Cardarang`, and are kept in the device backup.
- The app closes the collection when it moves to the background and reopens it on the next
  call; an extension opens it only for the moment it writes. Concurrent writers wait on each
  other through SQLite's busy timeout, which the core sets.
- This replaces the "Data" rule of ADR 0009; the rest of ADR 0009 stands.

## Consequences

- The share extension and the lock-screen action write drafts straight into the collection.
- Every Apple target that touches the collection carries the App Group entitlement.
- A long write must not run as the app goes to the background; the app's calls to the core are
  short and serialised, and closing waits for the one in progress.
