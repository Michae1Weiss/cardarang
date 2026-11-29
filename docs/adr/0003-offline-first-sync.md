# 0003 Offline-first sync: full copy per device, last-writer-wins, reviews as a set

- Status: accepted
- Date: 2026-11-29
- Deciders: the owner, Claude

## Context

Every device must work without a connection and still end up with the same cards and the
same due dates ([PRODUCT.md](../../PRODUCT.md) "Offline first"). The owner runs a Linux server
at home, which can host the sync server and the web app.

## Options

1. A cloud service (iCloud, a hosted database): no server to run, but tied to one vendor and
   not available to the Linux and web apps alike.
2. Peer-to-peer or CRDT sync: no server, but much harder to reason about and to debug.
3. A central server of our own, with a full copy of the collection on every device and a
   change log by update sequence number (usn), as Anki does.

## Decision

Option 3.

- Every row has a UUID v7 id and a `usn`; `-1` marks a local change not yet pushed.
- A sync pulls the server's changes since the last pull, merges them, then pushes the local
  ones.
- Decks and cards merge last-writer-wins on `modified_ms`; a tie falls back to the row's
  content, so every device picks the same winner.
- Reviews are immutable and merge as a set union; the touched cards are replayed
  ([ADR 0002](0002-review-log-is-the-truth.md)).
- Deletions are tombstones (`deleted = 1`), so they travel like any other change.
- The server runs the same `Collection`; the core reaches it through the `SyncServer` trait and
  does no network I/O itself.

## Consequences

- Two devices editing the same card offline: the later edit wins, the other is lost.
  Acceptable for flashcards.
- Tombstones are never purged yet; the database grows by the rows it deleted.
- Media files (images, audio) will need their own transfer, by content hash, next to the rows.
