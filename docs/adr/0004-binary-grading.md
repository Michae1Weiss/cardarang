# 0004 Two grades with FSRS: knew it or not

- Status: accepted
- Date: 2026-11-29
- Deciders: the owner, Claude

## Context

Studying should be one swipe: right when I knew it, left when I didn't
([PRODUCT.md](../../PRODUCT.md) "Studying is binary"). FSRS, like Anki, is usually used with four
grades (Again, Hard, Good, Easy). The question was whether two are enough for good scheduling.

- The FSRS FAQ: using only Again and Good works fine, and is in some cases even more accurate;
  FSRS is about equally accurate for people who rarely press Hard and Easy and for people who
  use all four ([forum, quoting the FAQ](https://forums.ankiweb.net/t/does-using-all-4-answer-buttons-make-fsrs-more-accurate/70312)).
- The same thread reports that replacing some Hard and Easy presses with Good made FSRS slightly
  worse: occasional extra grades carry a little information.
- Grading consistently matters more than the number of buttons, and two choices are the
  easiest to keep consistent ([Pass/Fail as default](https://forums.ankiweb.net/t/pass-fail-grading-as-default/34147)).
- No peer-reviewed study on this exact question was found.

## Options

1. Two grades only (Again, Good).
2. Two grades by default, an optional third gesture (swipe up = Easy), off unless switched on.
3. Four grades, as in Anki.

## Decision

Option 1 now; option 2 stays open. `Answer` has `Forgot` and `Knew`, stored as FSRS's grades 1
and 3, so a later Easy (4) needs no migration.

## Consequences

- Studying needs no decision beyond yes or no, which is what makes swiping possible.
- Scheduling may be marginally less precise than with well-used four buttons.
