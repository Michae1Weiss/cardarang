//! Collections written by earlier versions open in the current one with nothing lost.

use cardarang_core::{Answer, CardId, Collection, Error, Now, StudyCounts};
use rusqlite::Connection;

/// 2026-11-23 08:00 CET.
const MORNING: i64 = 1_795_417_200_000;

fn at(ms: i64) -> Now {
    Now::new(ms, 3600)
}

/// The first schema as the first release wrote it, with one deck, one card and one answer.
fn first_version(path: &std::path::Path) {
    let db = Connection::open(path).unwrap();
    db.execute_batch(&format!(
        "CREATE TABLE decks (id TEXT PRIMARY KEY, name TEXT NOT NULL, parent_id TEXT REFERENCES decks(id),
             modified_ms INTEGER NOT NULL, deleted INTEGER NOT NULL DEFAULT 0, usn INTEGER NOT NULL DEFAULT -1);
         CREATE TABLE cards (id TEXT PRIMARY KEY, deck_id TEXT NOT NULL REFERENCES decks(id),
             front TEXT NOT NULL, back TEXT NOT NULL, created_ms INTEGER NOT NULL,
             modified_ms INTEGER NOT NULL, deleted INTEGER NOT NULL DEFAULT 0, usn INTEGER NOT NULL DEFAULT -1);
         CREATE TABLE reviews (id TEXT PRIMARY KEY, card_id TEXT NOT NULL REFERENCES cards(id),
             answer INTEGER NOT NULL, reviewed_ms INTEGER NOT NULL, utc_offset_secs INTEGER NOT NULL,
             usn INTEGER NOT NULL DEFAULT -1);
         CREATE INDEX reviews_by_card ON reviews(card_id, reviewed_ms);
         CREATE TABLE schedules (card_id TEXT PRIMARY KEY REFERENCES cards(id), stability REAL NOT NULL,
             difficulty REAL NOT NULL, stability_fast REAL NOT NULL, last_review_ms INTEGER NOT NULL,
             due_ms INTEGER NOT NULL);
         CREATE INDEX schedules_by_due ON schedules(due_ms);
         CREATE TABLE meta (key TEXT PRIMARY KEY, value INTEGER NOT NULL);
         INSERT INTO decks (id, name, modified_ms) VALUES ('d', 'German', {MORNING});
         INSERT INTO cards (id, deck_id, front, back, created_ms, modified_ms)
             VALUES ('c', 'd', 'der Apfel', 'the apple', {MORNING}, {MORNING});
         INSERT INTO reviews (id, card_id, answer, reviewed_ms, utc_offset_secs, usn)
             VALUES ('r', 'c', 1, {MORNING}, 3600, 0);"
    ))
    .unwrap();
}

#[test]
fn a_first_version_collection_keeps_its_cards_and_answers() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("collection.sqlite");
    first_version(&path);

    let mut col = Collection::open(&path).unwrap();
    let card = col.card(&CardId("c".into())).unwrap();
    assert_eq!((card.front.text.as_str(), card.back.text.as_str()), ("der Apfel", "the apple"));
    assert!(card.front.media.is_empty());
    assert_eq!(col.reviewed_today(at(MORNING)).unwrap(), 1);

    // The old answer counts and can be undone like a new one.
    assert_eq!(col.undo_last_review(at(MORNING + 60_000)).unwrap(), Some(card.id.clone()));
    assert_eq!(col.study_counts(None, at(MORNING)).unwrap(), StudyCounts { due: 0, new: 1 });
    col.answer(&card.id, Answer::Knew, at(MORNING)).unwrap();

    // Schema 3: the deck has a colour of its own and no symbol.
    let deck = &col.decks().unwrap()[0];
    assert!(!deck.color.is_empty());
    assert_eq!(deck.symbol, "");
    // Schema 4: no picture has a width of its own.
    assert!(col.card(&card.id).unwrap().back.widths.is_empty());
    // Schema 5: every picture comes after the text.
    assert!(col.card(&card.id).unwrap().back.places.is_empty());
    // Schema 6: no picture stands beside another.
    assert!(col.card(&card.id).unwrap().back.beside.is_empty());
    // Schema 7: no picture has a border.
    assert!(col.card(&card.id).unwrap().back.borders.is_empty());
    drop(col);

    // Opening again runs no step twice.
    assert_eq!(Collection::open(&path).unwrap().reviewed_today(at(MORNING)).unwrap(), 1);
}

#[test]
fn a_collection_from_a_newer_app_is_refused() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("collection.sqlite");
    Connection::open(&path).unwrap().pragma_update(None, "user_version", 99).unwrap();
    assert!(matches!(Collection::open(&path), Err(Error::NewerCollection(99))));
}
