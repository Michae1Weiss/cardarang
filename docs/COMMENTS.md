# Comment convention

Rust (the core, GTK 4 + libadwaita on Linux); the same rules apply to Swift and the web front
end in their own doc-comment syntax. Based on Ousterhout, *A Philosophy of Software Design*,
ch. 13–15, as in the owner's wot-blitz project. AI assistants err toward too many comments, so
every rule here is a **test**, not a taste.

## 0. The one rule

A comment states what the reader cannot get from the code next to it. Nothing else.

## 1. When a comment is mandatory

A declaration (`//!` module, `///` item or field) gets a comment **if and only if** at least one
of these has a non-empty answer:

- unit or time base: UTC milliseconds (`*_ms`), seconds, pixels, fraction of the width
- valid range, bounds, what `None` / empty / `0` means (`scope: None` = all decks)
- invariant, and who is its sole writer (`schedules` is written only by `store_schedule`)
- side effect: database write, `usn` set to pending, a sync stamp, a page pushed or popped
- ordering or lifecycle assumption (a transaction, a GTK signal order, who holds the strong `Rc`)
- `# Errors` / `# Panics`, only on real API surface (the core's `pub` items)

Nothing to say → no comment. Every file has a `//!` of at most 5 lines: what it owns, what it is
the sole writer of, where its rules live.

## 2. Three kinds of "why", three homes

| Why the **product** has this rule (swipe, two grades, 04:00 rollover) | [PRODUCT.md](../PRODUCT.md) or an [ADR](adr/README.md) |
|---|---|
| Why the **code** is shaped like this (data shape, ordering, error handling) | a comment |
| Why it **changed** | the commit message, or a new ADR |

Code points at a rule with one line in the `//!`: `Rules: docs/adr/0003-offline-first-sync.md`.
A pointer inside a body only for a contract between modules. Targets are files or heading
anchors in the repository, never line numbers or outside pages. The pointer never replaces the
contract: the comment still says what the code does.

## 3. Budget

- `//!`: at most 5 lines.
- `///`: 1–3 lines. Longer means the interface is too complex, or it is design text: fix that.
- `//` inside a body: only where a reader would ask "why?". Never narrate steps.

## 4. Banned

- **History**: "was", "used to", "now", "v2", "after the fix", "we", "you", any previous state.
- A comment that could be written from the line next to it, or re-spells the identifier.
  Test: it must use different words than the name.
- Implementation detail in an interface comment. If the interface cannot be described without
  it, the module is shallow: redesign, do not document.
- Intent without content ("on purpose", "deliberately", "important"): state the invariant.
- Commented-out code, banners (`// ==== SYNC ====`), author or changelog notes, `TODO` without
  an issue number, `/// Returns a bool.`

## 5. Rust and GTK specifics

- `#[must_use]`, newtypes (`CardId`, `DeckId`) and enums state constraints better than comments.
- SQL: a comment for what the query cannot show (why a CTE is recursive, why foreign keys are
  deferred), never a prose copy of the query.
- GTK: who holds the strong reference is a lifecycle fact and gets a comment where the strong
  clone is made; `#[weak]` captures need none.
- Constants: comment only a **constraint** ("below 6 px a press counts as a tap"), never "feels
  right".
- Tests are documentation: `a_synced_review_cannot_be_undone` beats any comment. Name a test
  after the rule it guards; no comment above a well-named test.

## 6. Before / after, from this codebase

A module header that retells the sync design, which belongs to the ADR →

```rust
//! Offline-first sync through a central server.
//!
//! Every device holds a full copy of the collection. A sync exchanges only
//! rows changed since the last one:
//! - decks and cards merge last-writer-wins on `modified_ms`;
//! ... (12 lines)
```

becomes

```rust
//! Sync: the client's `sync`, the server's `changes_since` / `accept_push`, and the merge
//! both sides share. No I/O: the transport is behind [`SyncServer`].
//! Rules: docs/adr/0003-offline-first-sync.md
```

Product rationale on a type →

```rust
/// The only two grades the app offers. FSRS works well with just
/// Again/Good, and a binary choice is what makes swiping possible.
```

becomes

```rust
/// Stored as FSRS grades 1 and 3, so Hard (2) and Easy (4) fit in without a migration.
/// Rules: docs/adr/0004-binary-grading.md
```

A lifecycle fact the code cannot show, kept as it is:

```rust
// These handlers hold the only strong references to the session, so it
// lives exactly as long as the page.
```

## 7. Names

Precise names: `due_ms`, not `due`. One concept, one name, everywhere, as in the
[glossary](glossary.md). Hard to name means the thing does two jobs: split it.

## 8. Workflow and review

Write the `//!` before the first item and the `///` before the body. Apply this convention to
code you write or touch; existing files are not rewritten in bulk.

Delete on: repeats the code · history · product rationale in code · interface leaks
implementation. Comment and code disagree → a bug: report it. Non-obvious code without a
comment → simplify first, comment second.
