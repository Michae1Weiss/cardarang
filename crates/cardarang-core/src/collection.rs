use std::path::Path;

use fsrs::MemoryState;
use rusqlite::{Connection, OptionalExtension, params};
use uuid::Uuid;

use crate::schedule::{Answer, Review, Schedule, Scheduler};
use crate::time::Now;
use crate::{Error, Result};

/// Cards forgotten moments ago may be shown slightly early rather than ending
/// the session while one or two cards wait out their last few minutes.
const LEARN_AHEAD_MS: i64 = 20 * 60_000;

const DEFAULT_NEW_PER_DAY: i64 = 20;
const DEFAULT_RETENTION: f32 = 0.9;

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct DeckId(pub String);

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct CardId(pub String);

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Deck {
    pub id: DeckId,
    pub name: String,
    pub parent: Option<DeckId>,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Card {
    pub id: CardId,
    pub deck: DeckId,
    pub front: String,
    pub back: String,
}

/// What the "Study N cards" button shows. Counts cover a deck and all of its
/// sub-decks.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct StudyCounts {
    pub due: u32,
    pub new: u32,
}

impl StudyCounts {
    pub fn total(self) -> u32 {
        self.due + self.new
    }
}

const SCHEMA: &str = "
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
-- Source of truth for scheduling: append-only, one row per answer.
CREATE TABLE IF NOT EXISTS reviews (
    id              TEXT PRIMARY KEY,
    card_id         TEXT NOT NULL REFERENCES cards(id),
    answer          INTEGER NOT NULL,
    reviewed_ms     INTEGER NOT NULL,
    utc_offset_secs INTEGER NOT NULL,
    usn             INTEGER NOT NULL DEFAULT -1
);
CREATE INDEX IF NOT EXISTS reviews_by_card ON reviews(card_id, reviewed_ms);
-- Cache of replaying each card's reviews; no row means the card is new.
CREATE TABLE IF NOT EXISTS schedules (
    card_id        TEXT PRIMARY KEY REFERENCES cards(id),
    stability      REAL NOT NULL,
    difficulty     REAL NOT NULL,
    stability_fast REAL NOT NULL,
    last_review_ms INTEGER NOT NULL,
    due_ms         INTEGER NOT NULL
);
CREATE INDEX IF NOT EXISTS schedules_by_due ON schedules(due_ms);
-- Sync bookkeeping, e.g. the last server usn pulled.
CREATE TABLE IF NOT EXISTS meta (
    key   TEXT PRIMARY KEY,
    value INTEGER NOT NULL
);
";

/// Every synced row carries a `usn` (update sequence number). On a client,
/// `PENDING` marks a local change not yet pushed; on the server, `usn` is the
/// sequence number of the push that last changed the row.
pub(crate) const PENDING: i64 = -1;

/// Ids of a deck and every deck beneath it, bound to `?1`.
const SCOPE_CTE: &str = "
WITH RECURSIVE scope(id) AS (
    SELECT id FROM decks WHERE (?1 IS NULL OR id = ?1) AND deleted = 0
    UNION
    SELECT d.id FROM decks d JOIN scope s ON d.parent_id = s.id WHERE d.deleted = 0
)";

pub struct Collection {
    pub(crate) db: Connection,
    pub(crate) scheduler: Scheduler,
    new_per_day: i64,
}

impl Collection {
    pub fn open(path: &Path) -> Result<Self> {
        Self::from_connection(Connection::open(path)?)
    }

    pub fn open_in_memory() -> Result<Self> {
        Self::from_connection(Connection::open_in_memory()?)
    }

    fn from_connection(db: Connection) -> Result<Self> {
        db.execute_batch("PRAGMA foreign_keys = ON; PRAGMA journal_mode = WAL;")?;
        db.execute_batch(SCHEMA)?;
        Ok(Self {
            db,
            scheduler: Scheduler::new(DEFAULT_RETENTION),
            new_per_day: DEFAULT_NEW_PER_DAY,
        })
    }

    pub fn create_deck(&self, name: &str, parent: Option<&DeckId>, now: Now) -> Result<DeckId> {
        let name = non_empty(name, "deck name")?;
        let id = DeckId(Uuid::now_v7().to_string());
        self.db.execute(
            "INSERT INTO decks (id, name, parent_id, modified_ms) VALUES (?1, ?2, ?3, ?4)",
            params![id.0, name, parent.map(|p| &p.0), now.ms],
        )?;
        Ok(id)
    }

    pub fn decks(&self) -> Result<Vec<Deck>> {
        let mut stmt = self
            .db
            .prepare("SELECT id, name, parent_id FROM decks WHERE deleted = 0 ORDER BY name")?;
        let rows = stmt.query_map([], |r| {
            Ok(Deck {
                id: DeckId(r.get(0)?),
                name: r.get(1)?,
                parent: r.get::<_, Option<String>>(2)?.map(DeckId),
            })
        })?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    pub fn rename_deck(&self, id: &DeckId, name: &str, now: Now) -> Result<()> {
        let name = non_empty(name, "deck name")?;
        let changed = self.db.execute(
            "UPDATE decks SET name = ?2, modified_ms = ?3, usn = -1 WHERE id = ?1 AND deleted = 0",
            params![id.0, name, now.ms],
        )?;
        if changed == 0 { Err(Error::NotFound) } else { Ok(()) }
    }

    /// Deletes the deck together with its sub-decks and all of their cards.
    pub fn delete_deck(&mut self, id: &DeckId, now: Now) -> Result<()> {
        let tx = self.db.transaction()?;
        tx.execute(
            &format!(
                "{SCOPE_CTE}
                 UPDATE cards SET deleted = 1, modified_ms = ?2, usn = -1
                 WHERE deck_id IN scope AND deleted = 0"
            ),
            params![id.0, now.ms],
        )?;
        let decks = tx.execute(
            &format!(
                "{SCOPE_CTE}
                 UPDATE decks SET deleted = 1, modified_ms = ?2, usn = -1 WHERE id IN scope"
            ),
            params![id.0, now.ms],
        )?;
        if decks == 0 {
            return Err(Error::NotFound);
        }
        tx.commit()?;
        Ok(())
    }

    /// Number of cards in a deck and its sub-decks; `None` means all decks.
    pub fn card_count(&self, scope: Option<&DeckId>) -> Result<u32> {
        let count: i64 = self.db.query_row(
            &format!(
                "{SCOPE_CTE}
                 SELECT COUNT(*) FROM cards WHERE deleted = 0 AND deck_id IN scope"
            ),
            params![scope.map(|d| &d.0)],
            |r| r.get(0),
        )?;
        Ok(count as u32)
    }

    /// Answers given since the current study day began, on any device.
    pub fn reviewed_today(&self, now: Now) -> Result<u32> {
        let count: i64 = self.db.query_row(
            "SELECT COUNT(*) FROM reviews WHERE reviewed_ms >= ?1",
            [now.day_start()],
            |r| r.get(0),
        )?;
        Ok(count as u32)
    }

    pub fn add_card(&self, deck: &DeckId, front: &str, back: &str, now: Now) -> Result<CardId> {
        let front = non_empty(front, "front")?;
        let id = CardId(Uuid::now_v7().to_string());
        self.db.execute(
            "INSERT INTO cards (id, deck_id, front, back, created_ms, modified_ms)
             VALUES (?1, ?2, ?3, ?4, ?5, ?5)",
            params![id.0, deck.0, front, back.trim(), now.ms],
        )?;
        Ok(id)
    }

    pub fn update_card(&self, id: &CardId, front: &str, back: &str, now: Now) -> Result<()> {
        let front = non_empty(front, "front")?;
        let changed = self.db.execute(
            "UPDATE cards SET front = ?2, back = ?3, modified_ms = ?4, usn = -1
             WHERE id = ?1 AND deleted = 0",
            params![id.0, front, back.trim(), now.ms],
        )?;
        if changed == 0 { Err(Error::NotFound) } else { Ok(()) }
    }

    /// Soft delete: the row stays as a tombstone so sync can propagate it.
    pub fn delete_card(&self, id: &CardId, now: Now) -> Result<()> {
        let changed = self.db.execute(
            "UPDATE cards SET deleted = 1, modified_ms = ?2, usn = -1 WHERE id = ?1 AND deleted = 0",
            params![id.0, now.ms],
        )?;
        if changed == 0 { Err(Error::NotFound) } else { Ok(()) }
    }

    pub fn card(&self, id: &CardId) -> Result<Card> {
        self.db
            .query_row(
                "SELECT id, deck_id, front, back FROM cards WHERE id = ?1 AND deleted = 0",
                [&id.0],
                card_from_row,
            )
            .optional()?
            .ok_or(Error::NotFound)
    }

    pub fn cards_in_deck(&self, deck: &DeckId) -> Result<Vec<Card>> {
        let mut stmt = self.db.prepare(
            "SELECT id, deck_id, front, back FROM cards
             WHERE deck_id = ?1 AND deleted = 0 ORDER BY created_ms",
        )?;
        let rows = stmt.query_map([&deck.0], card_from_row)?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// Counts for the rest of today; `scope = None` means all decks.
    pub fn study_counts(&self, scope: Option<&DeckId>, now: Now) -> Result<StudyCounts> {
        let scope = scope.map(|d| &d.0);
        let due: i64 = self.db.query_row(
            &format!(
                "{SCOPE_CTE}
                 SELECT COUNT(*) FROM cards c JOIN schedules s ON s.card_id = c.id
                 WHERE c.deleted = 0 AND c.deck_id IN scope AND s.due_ms < ?2"
            ),
            params![scope, now.next_day_start()],
            |r| r.get(0),
        )?;
        let available_new: i64 = self.db.query_row(
            &format!(
                "{SCOPE_CTE}
                 SELECT COUNT(*) FROM cards c LEFT JOIN schedules s ON s.card_id = c.id
                 WHERE c.deleted = 0 AND c.deck_id IN scope AND s.card_id IS NULL"
            ),
            params![scope],
            |r| r.get(0),
        )?;
        let new = available_new.min(self.new_remaining_today(now)?);
        Ok(StudyCounts { due: due as u32, new: new as u32 })
    }

    /// The card to show next, or `None` when the session is finished.
    /// Order: overdue cards first, then new cards within today's limit, then
    /// recently forgotten cards that are due within the learn-ahead window.
    pub fn next_card(&self, scope: Option<&DeckId>, now: Now) -> Result<Option<Card>> {
        let scope = scope.map(|d| &d.0);
        if let Some(card) = self.next_due_before(scope, now.ms)? {
            return Ok(Some(card));
        }
        if self.new_remaining_today(now)? > 0 {
            let new = self
                .db
                .query_row(
                    &format!(
                        "{SCOPE_CTE}
                         SELECT c.id, c.deck_id, c.front, c.back
                         FROM cards c LEFT JOIN schedules s ON s.card_id = c.id
                         WHERE c.deleted = 0 AND c.deck_id IN scope AND s.card_id IS NULL
                         ORDER BY c.created_ms LIMIT 1"
                    ),
                    params![scope],
                    card_from_row,
                )
                .optional()?;
            if new.is_some() {
                return Ok(new);
            }
        }
        self.next_due_before(scope, now.ms + LEARN_AHEAD_MS)
    }

    pub fn answer(&mut self, card: &CardId, answer: Answer, now: Now) -> Result<()> {
        let previous = self.schedule(card)?;
        let schedule = self.scheduler.apply(previous.as_ref(), Review { answer, at: now })?;
        let tx = self.db.transaction()?;
        tx.execute(
            "INSERT INTO reviews (id, card_id, answer, reviewed_ms, utc_offset_secs)
             VALUES (?1, ?2, ?3, ?4, ?5)",
            params![Uuid::now_v7().to_string(), card.0, answer.to_db(), now.ms, now.utc_offset_secs],
        )?;
        store_schedule(&tx, card, Some(&schedule))?;
        tx.commit()?;
        Ok(())
    }

    /// Removes the most recent review and rebuilds that card's schedule.
    /// Returns the card so the UI can show it again.
    ///
    /// Only reviews not yet synced can be undone: other devices merge reviews
    /// as a growing set, so a synced review can never be taken back.
    pub fn undo_last_review(&mut self) -> Result<Option<CardId>> {
        let last: Option<(String, String)> = self
            .db
            .query_row(
                "SELECT id, card_id FROM reviews WHERE usn = ?1
                 ORDER BY reviewed_ms DESC, id DESC LIMIT 1",
                [PENDING],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()?;
        let Some((review_id, card_id)) = last else { return Ok(None) };
        let card = CardId(card_id);
        let tx = self.db.transaction()?;
        tx.execute("DELETE FROM reviews WHERE id = ?1", [&review_id])?;
        let schedule = self.scheduler.replay(&reviews_of(&tx, &card)?)?;
        store_schedule(&tx, &card, schedule.as_ref())?;
        tx.commit()?;
        Ok(Some(card))
    }

    fn next_due_before(&self, scope: Option<&String>, before_ms: i64) -> Result<Option<Card>> {
        Ok(self
            .db
            .query_row(
                &format!(
                    "{SCOPE_CTE}
                     SELECT c.id, c.deck_id, c.front, c.back
                     FROM cards c JOIN schedules s ON s.card_id = c.id
                     WHERE c.deleted = 0 AND c.deck_id IN scope AND s.due_ms <= ?2
                     ORDER BY s.due_ms LIMIT 1"
                ),
                params![scope, before_ms],
                card_from_row,
            )
            .optional()?)
    }

    /// The new-card limit is global: a new card counts against the day on
    /// which it was first answered, whichever deck it was studied from.
    fn new_remaining_today(&self, now: Now) -> Result<i64> {
        let introduced: i64 = self.db.query_row(
            "SELECT COUNT(*) FROM (
                 SELECT card_id, MIN(reviewed_ms) AS first FROM reviews GROUP BY card_id
             ) WHERE first >= ?1",
            [now.day_start()],
            |r| r.get(0),
        )?;
        Ok((self.new_per_day - introduced).max(0))
    }

    fn schedule(&self, card: &CardId) -> Result<Option<Schedule>> {
        Ok(self
            .db
            .query_row(
                "SELECT stability, difficulty, stability_fast, last_review_ms, due_ms
                 FROM schedules WHERE card_id = ?1",
                [&card.0],
                |r| {
                    Ok(Schedule {
                        memory: MemoryState {
                            stability: r.get(0)?,
                            difficulty: r.get(1)?,
                            stability_fast: r.get(2)?,
                        },
                        last_review_ms: r.get(3)?,
                        due_ms: r.get(4)?,
                    })
                },
            )
            .optional()?)
    }
}

pub(crate) fn reviews_of(db: &Connection, card: &CardId) -> Result<Vec<Review>> {
    let mut stmt = db.prepare(
        "SELECT answer, reviewed_ms, utc_offset_secs FROM reviews
         WHERE card_id = ?1 ORDER BY reviewed_ms, id",
    )?;
    let rows = stmt.query_map([&card.0], |r| {
        Ok(Review { answer: Answer::from_db(r.get(0)?), at: Now::new(r.get(1)?, r.get(2)?) })
    })?;
    Ok(rows.collect::<rusqlite::Result<_>>()?)
}

pub(crate) fn store_schedule(db: &Connection, card: &CardId, schedule: Option<&Schedule>) -> Result<()> {
    match schedule {
        None => db.execute("DELETE FROM schedules WHERE card_id = ?1", [&card.0])?,
        Some(s) => db.execute(
            "INSERT OR REPLACE INTO schedules
             (card_id, stability, difficulty, stability_fast, last_review_ms, due_ms)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
            params![
                card.0,
                s.memory.stability,
                s.memory.difficulty,
                s.memory.stability_fast,
                s.last_review_ms,
                s.due_ms
            ],
        )?,
    };
    Ok(())
}

fn card_from_row(r: &rusqlite::Row) -> rusqlite::Result<Card> {
    Ok(Card { id: CardId(r.get(0)?), deck: DeckId(r.get(1)?), front: r.get(2)?, back: r.get(3)? })
}

fn non_empty<'a>(value: &'a str, field: &'static str) -> Result<&'a str> {
    let trimmed = value.trim();
    if trimmed.is_empty() { Err(Error::Empty(field)) } else { Ok(trimmed) }
}
