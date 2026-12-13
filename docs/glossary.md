# Glossary

The project's terms. Code uses the same words (snake case), so a term can be searched in both.

**card**
: A front and a back in one deck. Its id is a UUID v7.

**side** (`Side`)
: The front or the back of a card: Markdown text and an ordered list of media (ADR 0007).

**medium** (`Media`, `MediaId`)
: An image, audio or video file, named by the SHA-256 of its bytes and never changed.

**picture width** (`Side::widths`)
: The width in points a picture was given on one side of a card; without one it shows at its
own size (ADR 0014).

**picture place** (`Side::places`)
: How many paragraphs of a side's text come before a picture; without one it comes after the
text (ADR 0015).

**row**, **beside** (`Side::beside`)
: Pictures side by side on one line of a side: each after the first stands beside the picture
before it (ADR 0017).

**picture border** (`Side::borders`, `PictureBorder`)
: How a picture is set off from the page on one side of a card: a shadow, an outline or a
frame, a white mat as on a printed photo; without one it has none (ADR 0018).

**part** (`Side::parts`)
: A side shown or edited as text and pictures in turn, built from its text, media and places.

**deck colour**, **symbol**
: How a deck is told apart (ADR 0013): a colour by name from the core's palette, derived from
  the id until one is picked, and one emoji or nothing, which shows the name's first letter.

**draft**
: A card whose back has no text and no media yet: captured quickly, explained later. Not
  studied until it has a back.

**deck**
: A named group of cards. Decks nest: a deck's **scope** is the deck and every deck beneath it;
  `scope: None` means all decks.

**review**
: One answer to one card: the grade, when, and the UTC offset at the time. Reviews are the
  record everything else is derived from (ADR 0002).

**slot** (`ReviewId`)
: One answer and its later changes: every review row of a slot shares the id of the first. The
  newest row counts; a row without a grade undoes the answer.

**grade** (`Answer`)
: `Knew` (swipe right) or `Forgot` (swipe left), FSRS grades 3 and 1 (ADR 0004).

**schedule**
: A card's FSRS memory state (stability, difficulty), its last review and its due time; a cache
  rebuilt by **replaying** the card's reviews.

**new card**
: A card with no reviews. At most 20 are introduced per study day, across all decks.

**learning**, **known**
: A card answered at least once is learning while its interval is under three weeks, known from
  then on (`KNOWN_AFTER_DAYS`).

**recall**
: The first answer of a study day to a card last answered on an earlier day: the answers that
  test memory. **Remembered** is the share of recalls answered `Knew`; FSRS aims at 90%.

**streak**
: Study days in a row with at least one answer, ending today, or yesterday while today has none.

**due**
: A card whose due time has passed. A card due within the **learn-ahead** window (20 minutes)
  may be shown early so a session does not stall on one card.

**study day**
: The day as the learner sees it: it starts at 04:00 local time, so a late-night session still
  counts as today.

**session**
: Studying until no card is left for now, in one deck's scope or all decks.

**collection**
: Everything of one user (decks, cards, reviews, schedules) in one SQLite file. The server holds
  a collection too.

**usn** (update sequence number)
: Which sync changed a row last. `-1` (**pending**) marks a local change not yet pushed.

**tombstone**
: A deleted row kept with `deleted = 1`, so the deletion syncs like any other change.

**the owner**
: The person this app is built for and who decides about it.
