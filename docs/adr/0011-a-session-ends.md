# 0011 A session ends: a forgotten card returns once, then waits at least ten minutes

- Status: accepted
- Date: 2026-11-29
- Deciders: the owner (reported the loops on the iPhone), Claude

## Context

Sessions are short: five minutes on a train ([PRODUCT.md](../../PRODUCT.md) 2). On the iPhone a
session could not end: a card forgotten again and again, or known seconds after a lapse, came
back at once, dozens of times. Two rules met:

- FSRS bases an interval on the time since the last answer. Answers seconds apart give intervals
  of seconds, so the card is due again before the next swipe.
- The learn-ahead window (20 minutes) shows a card due soon instead of ending the session.

## Options

1. **Keep both, add limits**: a minimum interval, and the learn-ahead for a card's first lapse of
   the day only.
2. Learning steps as in Anki (1 minute, 10 minutes) with their own state: more rules, and a
   second scheduler beside FSRS.
3. A session-level queue in each front end that shows every card at most twice: the rule would
   live in every front end instead of the core.

## Decision

- No answer schedules a card sooner than **10 minutes** later (`MIN_INTERVAL_MS`, Anki's default
  relearning step).
- The learn-ahead window brings back only a card whose latest answer is Forgot, and only for its
  **first Forgot of the study day**: one more try within the session.
- After that the card waits for its due time. If the session still runs then, it comes back;
  otherwise the session ends and the card counts as "later today".

## Consequences

- Every session ends: each card is shown at most twice in a row of quick answers.
- Forgetting a card twice moves its second retry 10 minutes away, which is also better spacing.
- Front ends need no session bookkeeping; `next_card` returning `None` is the end.
