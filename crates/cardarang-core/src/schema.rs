//! The database schema and its migrations. The version lives in `PRAGMA user_version`;
//! opening a collection runs every newer step in one transaction, oldest first.

use rusqlite::Connection;

use crate::{Error, Result};

/// Step `n` (1-based) takes a collection from version `n - 1` to `n`. Steps are never edited
/// once released: a change is a new step.
const STEPS: &[&str] = &[V1, V2, V3, V4, V5, V6, V7];

pub(crate) fn migrate(db: &mut Connection) -> Result<()> {
    let latest = STEPS.len() as i32;
    let version: i32 = db.query_row("PRAGMA user_version", [], |r| r.get(0))?;
    if version > latest {
        return Err(Error::NewerCollection(version));
    }
    if version == latest {
        return Ok(());
    }
    let tx = db.transaction()?;
    for step in &STEPS[version as usize..] {
        tx.execute_batch(step)?;
    }
    tx.pragma_update(None, "user_version", latest)?;
    tx.commit()?;
    Ok(())
}

/// The first schema. `IF NOT EXISTS` because collections of that version carry
/// `user_version` 0, the same as an empty file.
const V1: &str = "
CREATE TABLE IF NOT EXISTS decks (
    id          TEXT PRIMARY KEY,
    name        TEXT NOT NULL,
    parent_id   TEXT REFERENCES decks(id),
    modified_ms INTEGER NOT NULL,
    deleted     INTEGER NOT NULL DEFAULT 0,
    usn         INTEGER NOT NULL DEFAULT -1
);
CREATE TABLE IF NOT EXISTS cards (
    id          TEXT PRIMARY KEY,
    deck_id     TEXT NOT NULL REFERENCES decks(id),
    front       TEXT NOT NULL,
    back        TEXT NOT NULL,
    created_ms  INTEGER NOT NULL,
    modified_ms INTEGER NOT NULL,
    deleted     INTEGER NOT NULL DEFAULT 0,
    usn         INTEGER NOT NULL DEFAULT -1
);
CREATE TABLE IF NOT EXISTS reviews (
    id              TEXT PRIMARY KEY,
    card_id         TEXT NOT NULL REFERENCES cards(id),
    answer          INTEGER NOT NULL,
    reviewed_ms     INTEGER NOT NULL,
    utc_offset_secs INTEGER NOT NULL,
    usn             INTEGER NOT NULL DEFAULT -1
);
CREATE INDEX IF NOT EXISTS reviews_by_card ON reviews(card_id, reviewed_ms);
CREATE TABLE IF NOT EXISTS schedules (
    card_id        TEXT PRIMARY KEY REFERENCES cards(id),
    stability      REAL NOT NULL,
    difficulty     REAL NOT NULL,
    stability_fast REAL NOT NULL,
    last_review_ms INTEGER NOT NULL,
    due_ms         INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS schedules_by_due ON schedules(due_ms);
CREATE TABLE IF NOT EXISTS meta (
    key   TEXT PRIMARY KEY,
    value INTEGER NOT NULL
);
";

/// Media (ADR 0007), and reviews by slot: `answer` NULL undoes the slot's answer, and the
/// newest row of a slot (by `created_ms`, then `id`) is the one that counts.
const V2: &str = "
ALTER TABLE cards ADD COLUMN front_media TEXT NOT NULL DEFAULT '[]';
ALTER TABLE cards ADD COLUMN back_media TEXT NOT NULL DEFAULT '[]';

CREATE TABLE reviews_v2 (
    id              TEXT PRIMARY KEY,
    slot            TEXT NOT NULL,
    card_id         TEXT NOT NULL REFERENCES cards(id),
    answer          INTEGER,
    reviewed_ms     INTEGER NOT NULL,
    utc_offset_secs INTEGER NOT NULL,
    created_ms      INTEGER NOT NULL,
    usn             INTEGER NOT NULL DEFAULT -1
);
INSERT INTO reviews_v2 (id, slot, card_id, answer, reviewed_ms, utc_offset_secs, created_ms, usn)
    SELECT id, id, card_id, answer, reviewed_ms, utc_offset_secs, reviewed_ms, usn FROM reviews;
DROP TABLE reviews;
ALTER TABLE reviews_v2 RENAME TO reviews;
CREATE INDEX reviews_by_card ON reviews(card_id, reviewed_ms);
CREATE INDEX reviews_by_slot ON reviews(slot, created_ms);

CREATE VIEW graded_reviews AS
    SELECT r.* FROM reviews r
    WHERE r.answer IS NOT NULL AND NOT EXISTS (
        SELECT 1 FROM reviews n
        WHERE n.slot = r.slot
          AND (n.created_ms > r.created_ms OR (n.created_ms = r.created_ms AND n.id > r.id))
    );

CREATE TABLE media (
    id         TEXT PRIMARY KEY,
    kind       TEXT NOT NULL,
    mime       TEXT NOT NULL,
    size       INTEGER NOT NULL,
    width      INTEGER,
    height     INTEGER,
    created_ms INTEGER NOT NULL,
    usn        INTEGER NOT NULL DEFAULT -1
);
";

/// A deck's look (ADR 0013): a colour name and a symbol, empty for the defaults the core derives.
const V3: &str = "
ALTER TABLE decks ADD COLUMN color TEXT NOT NULL DEFAULT '';
ALTER TABLE decks ADD COLUMN symbol TEXT NOT NULL DEFAULT '';
";

/// The width a picture was given on a side (ADR 0014): a JSON object from media id to points.
const V4: &str = "
ALTER TABLE cards ADD COLUMN front_widths TEXT NOT NULL DEFAULT '{}';
ALTER TABLE cards ADD COLUMN back_widths TEXT NOT NULL DEFAULT '{}';
";

/// Each picture's place among the paragraphs of its side (ADR 0015).
const V5: &str = "
ALTER TABLE cards ADD COLUMN front_places TEXT NOT NULL DEFAULT '{}';
ALTER TABLE cards ADD COLUMN back_places TEXT NOT NULL DEFAULT '{}';
";

/// The pictures that stand in a row with the picture before them (ADR 0017): a JSON list of
/// media ids.
const V6: &str = "
ALTER TABLE cards ADD COLUMN front_beside TEXT NOT NULL DEFAULT '[]';
ALTER TABLE cards ADD COLUMN back_beside TEXT NOT NULL DEFAULT '[]';
";

/// The border each picture is drawn with (ADR 0018): a JSON object of media id to its name.
const V7: &str = "
ALTER TABLE cards ADD COLUMN front_borders TEXT NOT NULL DEFAULT '{}';
ALTER TABLE cards ADD COLUMN back_borders TEXT NOT NULL DEFAULT '{}';
";
