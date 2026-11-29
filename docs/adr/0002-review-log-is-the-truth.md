# 0002 The review log is the source of truth; schedules are a cache

- Status: accepted
- Date: 2026-11-29
- Deciders: the owner, Claude

## Context

A card's next due date follows from every answer ever given to it. Answers come from several
devices, sometimes offline, and the user wants to undo or change an answer
([PRODUCT.md](../../PRODUCT.md) "Studying"). Storing only the current schedule makes all three
lossy: a merged answer from another device cannot be put into the right place in time.

## Options

1. Store the current schedule only, update it in place on every answer.
2. Store every answer (a review: card, grade, time, UTC offset) and derive the schedule by
   replaying the card's reviews through FSRS; keep the result in a table as a cache.

## Decision

Option 2. `reviews` is the record; `schedules` is rebuilt from it whenever a card's reviews
change (an answer, an undo, a sync that brings reviews from elsewhere). FSRS runs through the
`fsrs` crate with its default parameters and a desired retention of 0.9.

## Consequences

- Undo, sync and a later change of FSRS parameters all reduce to "replay the card".
- Reviews are never edited in place; changing a grade adds information instead of rewriting
  history (the schema for that is still to be designed).
- A replay costs one pass over a card's reviews: cheap per card, not free over a whole
  collection.
