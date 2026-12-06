# 0013 A deck has a colour and a symbol, stored by name and synced like its name

- Status: accepted
- Date: 2026-12-06
- Deciders: the owner (option A of the mockups: colour and symbol, as Reminders' lists), Claude

## Context

Decks were told apart by name only; in a sidebar or a list of several language decks that is
slow to scan. Every front end (iPhone, Mac, Linux, web) must show a deck the same way, and a
change on one device must reach the others.

## Options

1. Colour and symbol chosen per deck, as Reminders' lists.
2. A progress ring per deck: informative, but every deck looks alike.
3. Large coloured tiles on home: needs a colour anyway, and suits few decks only.

## Decision

Option 1.

- Two columns on `decks` (schema 3): `color` and `symbol`, both text, empty by default.
- `color` is a name from `DECK_COLORS` in the core (red, orange, yellow, green, mint, teal, blue,
  indigo, purple, pink, brown, gray); each front end draws the name in its own palette. A deck
  without one gets a colour derived from its id (FNV-1a), the same on every device and never
  gray, so decks differ from the start without a choice.
- `symbol` is one emoji, such as a flag, at most 32 bytes; empty shows the first letter of the
  name. No platform icon names, which only Apple could draw.
- Both travel in `DeckRow` and merge last-writer-wins with the rest of the deck
  ([ADR 0003](0003-offline-first-sync.md)); rows from before schema 3 read as empty.

## Consequences

- A changed colour or symbol counts as a change of the deck: it moves `modified_ms`, so a rename
  on one device and a new colour on another at the same time keep only the later of the two.
- The GTK app shows decks without their look until it draws `color` and `symbol` too.
