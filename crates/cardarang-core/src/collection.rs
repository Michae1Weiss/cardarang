//! A user's collection: decks, cards, media and reviews in one SQLite file, the media files
//! in a folder next to it. Sole writer of the database; `schedules` is written only through
//! `store_schedule`, from a replay of the card's graded reviews.

use std::cell::RefCell;
use std::collections::{BTreeMap, HashMap};
use std::path::Path;

use fsrs::MemoryState;
use rusqlite::{Connection, OptionalExtension, params};
use uuid::Uuid;

use crate::media::{Media, MediaId, MediaKind, MediaStore};
use crate::schedule::{Answer, Review, Schedule, Scheduler};
use crate::side::{PICTURE_WIDTHS, PictureBorder, Side};
use crate::time::Now;
use crate::{Error, Result, schema};

/// A card forgotten moments ago may be shown slightly early rather than ending the session
/// while it waits out its last few minutes; once a day, so a session always ends.
/// Rules: docs/adr/0011-a-session-ends.md
const LEARN_AHEAD_MS: i64 = 20 * 60_000;

const DEFAULT_NEW_PER_DAY: i64 = 20;

/// The card `c` may be shown before its due time by the learn-ahead window: its latest answer
/// is Forgot and it is its only Forgot since `?4`, the study day's start.
const BROUGHT_BACK_EARLY: &str = "(
    (SELECT g.answer FROM graded_reviews g WHERE g.card_id = c.id
     ORDER BY g.reviewed_ms DESC, g.created_ms DESC LIMIT 1) = 1
    AND (SELECT COUNT(*) FROM graded_reviews g WHERE g.card_id = c.id
         AND g.answer = 1 AND g.reviewed_ms >= ?4) = 1)";
const DEFAULT_RETENTION: f32 = 0.9;

/// Another process (the MCP server, the app) may hold the write lock this long.
const BUSY_TIMEOUT_MS: i64 = 5_000;

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct DeckId(pub String);

#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct CardId(pub String);

/// The slot of an answer: the id of the first review given for it, kept by every later
/// change of that answer.
#[derive(Clone, Debug, PartialEq, Eq, Hash)]
pub struct ReviewId(pub String);

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Deck {
    pub id: DeckId,
    pub name: String,
    pub parent: Option<DeckId>,
    /// One of [`DECK_COLORS`]: the one chosen, else one derived from the id.
    pub color: String,
    /// An emoji, such as a flag; empty shows the name's first letter.
    pub symbol: String,
}

/// The colours a deck can have, by name, so every front end draws them its own way (ADR 0013).
pub const DECK_COLORS: [&str; 12] =
    ["red", "orange", "yellow", "green", "mint", "teal", "blue", "indigo", "purple", "pink", "brown", "gray"];

/// The longest symbol in bytes: a flag is 8, a family emoji about 25.
const MAX_SYMBOL_BYTES: usize = 32;

/// The colour of a deck that has none chosen: the same on every device, and spread over the
/// palette so that decks differ from the start. Gray is left for the learner to pick.
fn default_color(id: &DeckId) -> &'static str {
    // FNV-1a over the id; the end of a UUID v7 is random, its start a timestamp.
    let hash = id.0.bytes().fold(0xcbf2_9ce4_8422_2325_u64, |h, b| (h ^ u64::from(b)).wrapping_mul(0x100_0000_01b3));
    DECK_COLORS[(hash % (DECK_COLORS.len() as u64 - 1)) as usize]
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Card {
    pub id: CardId,
    pub deck: DeckId,
    pub front: Side,
    pub back: Side,
}

impl Card {
    /// A card without a back yet; never studied.
    pub fn is_draft(&self) -> bool {
        self.back.is_empty()
    }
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

/// The answer that currently counts in a slot; `None` when it was undone.
#[derive(Clone, Debug, PartialEq, Eq)]
pub struct ReviewSlot {
    pub card: CardId,
    pub answer: Option<Answer>,
}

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

/// Cards that can be studied: not deleted, not drafts. `Side` is stored trimmed with `'[]'`
/// for no media, so an empty back is exactly these two values.
pub(crate) const STUDYABLE: &str = "c.deleted = 0 AND NOT (c.back = '' AND c.back_media = '[]')";

const CARD_COLUMNS: &str =
    "c.id, c.deck_id, c.front, c.front_media, c.back, c.back_media, c.front_widths, c.back_widths,
     c.front_places, c.back_places, c.front_beside, c.back_beside, c.front_borders, c.back_borders";

pub struct Collection {
    pub(crate) db: Connection,
    pub(crate) scheduler: Scheduler,
    pub(crate) media: MediaStore,
    new_per_day: i64,
}

impl Collection {
    /// Opens or creates the collection; its media live in `media/` beside the file.
    ///
    /// # Errors
    /// [`Error::NewerCollection`] if a newer version of the app wrote it.
    pub fn open(path: &Path) -> Result<Self> {
        let media = path.parent().unwrap_or(Path::new(".")).join("media");
        Self::from_connection(Connection::open(path)?, MediaStore::Dir(media))
    }

    /// A collection that lives only in memory, media included.
    pub fn open_in_memory() -> Result<Self> {
        Self::from_connection(Connection::open_in_memory()?, MediaStore::Memory(RefCell::new(HashMap::new())))
    }

    fn from_connection(mut db: Connection, media: MediaStore) -> Result<Self> {
        db.execute_batch(&format!(
            "PRAGMA foreign_keys = ON; PRAGMA journal_mode = WAL; PRAGMA synchronous = NORMAL;
             PRAGMA busy_timeout = {BUSY_TIMEOUT_MS};"
        ))?;
        schema::migrate(&mut db)?;
        Ok(Self {
            db,
            scheduler: Scheduler::new(DEFAULT_RETENTION),
            media,
            new_per_day: DEFAULT_NEW_PER_DAY,
        })
    }

    /// Changes whenever another connection (another process) commits to the database;
    /// front ends poll it to redraw after outside edits.
    pub fn data_version(&self) -> Result<i64> {
        Ok(self.db.query_row("PRAGMA data_version", [], |r| r.get(0))?)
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
            .prepare("SELECT id, name, parent_id, color, symbol FROM decks WHERE deleted = 0 ORDER BY name")?;
        let rows = stmt.query_map([], |r| {
            let id = DeckId(r.get(0)?);
            let color: String = r.get(3)?;
            Ok(Deck {
                color: if color.is_empty() { default_color(&id).to_owned() } else { color },
                id,
                name: r.get(1)?,
                parent: r.get::<_, Option<String>>(2)?.map(DeckId),
                symbol: r.get(4)?,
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

    /// Sets how the deck looks: `color` one of [`DECK_COLORS`], `symbol` an emoji or empty.
    ///
    /// # Errors
    /// [`Error::UnknownColor`] for any other colour; [`Error::SymbolTooLong`] for a symbol
    /// longer than one emoji.
    pub fn set_deck_style(&self, id: &DeckId, color: &str, symbol: &str, now: Now) -> Result<()> {
        if !DECK_COLORS.contains(&color) {
            return Err(Error::UnknownColor(color.to_owned()));
        }
        let symbol = symbol.trim();
        if symbol.len() > MAX_SYMBOL_BYTES {
            return Err(Error::SymbolTooLong);
        }
        let changed = self.db.execute(
            "UPDATE decks SET color = ?2, symbol = ?3, modified_ms = ?4, usn = -1
             WHERE id = ?1 AND deleted = 0",
            params![id.0, color, symbol, now.ms],
        )?;
        if changed == 0 { Err(Error::NotFound) } else { Ok(()) }
    }

    /// Puts the deck, with its sub-decks and cards, under `parent`; `None` makes it top-level.
    ///
    /// # Errors
    /// [`Error::DeckIntoItself`] when `parent` is the deck or one of its sub-decks;
    /// [`Error::NotFound`] when either deck does not exist.
    pub fn move_deck(&self, id: &DeckId, parent: Option<&DeckId>, now: Now) -> Result<()> {
        if let Some(parent) = parent {
            let (exists, inside): (bool, bool) = self.db.query_row(
                &format!(
                    "{SCOPE_CTE}
                     SELECT EXISTS (SELECT 1 FROM decks WHERE id = ?2 AND deleted = 0),
                            EXISTS (SELECT 1 FROM scope WHERE id = ?2)"
                ),
                params![id.0, parent.0],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )?;
            if inside {
                return Err(Error::DeckIntoItself);
            }
            if !exists {
                return Err(Error::NotFound);
            }
        }
        let changed = self.db.execute(
            "UPDATE decks SET parent_id = ?2, modified_ms = ?3, usn = -1 WHERE id = ?1 AND deleted = 0",
            params![id.0, parent.map(|p| &p.0), now.ms],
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

    /// Number of cards, drafts included, in a deck and its sub-decks; `None` means all decks.
    pub fn card_count(&self, scope: Option<&DeckId>) -> Result<u32> {
        self.count_cards(scope, "c.deleted = 0")
    }

    /// Number of drafts in a deck and its sub-decks; `None` means all decks.
    pub fn draft_count(&self, scope: Option<&DeckId>) -> Result<u32> {
        self.count_cards(scope, &format!("c.deleted = 0 AND NOT ({STUDYABLE})"))
    }

    /// Answers given since the current study day began, on any device.
    pub fn reviewed_today(&self, now: Now) -> Result<u32> {
        let count: i64 = self.db.query_row(
            "SELECT COUNT(*) FROM graded_reviews WHERE reviewed_ms >= ?1",
            [now.day_start()],
            |r| r.get(0),
        )?;
        Ok(count as u32)
    }

    /// # Errors
    /// [`Error::Empty`] for a front without text and media; [`Error::UnknownMedia`] for media
    /// not added with [`Collection::add_media`].
    pub fn add_card(&self, deck: &DeckId, front: &Side, back: &Side, now: Now) -> Result<CardId> {
        let (front, back) = (self.checked(front, true)?, self.checked(back, false)?);
        let id = CardId(Uuid::now_v7().to_string());
        self.db.execute(
            "INSERT INTO cards (id, deck_id, front, front_media, back, back_media, created_ms, modified_ms,
                                front_widths, back_widths, front_places, back_places, front_beside,
                                back_beside, front_borders, back_borders)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15)",
            params![
                id.0, deck.0, front.0, front.1, back.0, back.1, now.ms, front.2, back.2, front.3, back.3, front.4,
                back.4, front.5, back.5
            ],
        )?;
        Ok(id)
    }

    pub fn update_card(&self, id: &CardId, front: &Side, back: &Side, now: Now) -> Result<()> {
        let (front, back) = (self.checked(front, true)?, self.checked(back, false)?);
        let changed = self.db.execute(
            "UPDATE cards SET front = ?2, front_media = ?3, back = ?4, back_media = ?5,
                 modified_ms = ?6, front_widths = ?7, back_widths = ?8, front_places = ?9,
                 back_places = ?10, front_beside = ?11, back_beside = ?12, front_borders = ?13,
                 back_borders = ?14, usn = -1
             WHERE id = ?1 AND deleted = 0",
            params![
                id.0, front.0, front.1, back.0, back.1, now.ms, front.2, back.2, front.3, back.3, front.4, back.4,
                front.5, back.5
            ],
        )?;
        if changed == 0 { Err(Error::NotFound) } else { Ok(()) }
    }

    pub fn move_card(&self, id: &CardId, deck: &DeckId, now: Now) -> Result<()> {
        let changed = self.db.execute(
            "UPDATE cards SET deck_id = ?2, modified_ms = ?3, usn = -1
             WHERE id = ?1 AND deleted = 0
               AND EXISTS (SELECT 1 FROM decks WHERE id = ?2 AND deleted = 0)",
            params![id.0, deck.0, now.ms],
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

    /// Cards deleted at `since_ms` or later whose deck still exists, the latest deletion first:
    /// a "Recently Deleted" list. A deleted card stays as a tombstone for sync, so it can return.
    pub fn deleted_cards(&self, since_ms: i64) -> Result<Vec<Card>> {
        let mut stmt = self.db.prepare(&format!(
            "SELECT {CARD_COLUMNS} FROM cards c JOIN decks d ON d.id = c.deck_id
             WHERE c.deleted = 1 AND d.deleted = 0 AND c.modified_ms >= ?1
             ORDER BY c.modified_ms DESC, c.id"
        ))?;
        let cards = stmt.query_map([since_ms], card_from_row)?;
        Ok(cards.collect::<rusqlite::Result<_>>()?)
    }

    /// Brings a deleted card back, a change later than its deletion, so it syncs like an edit.
    ///
    /// # Errors
    /// [`Error::NotFound`] when the card is not deleted or its deck is.
    pub fn restore_card(&self, id: &CardId, now: Now) -> Result<()> {
        let changed = self.db.execute(
            "UPDATE cards SET deleted = 0, modified_ms = ?2, usn = -1
             WHERE id = ?1 AND deleted = 1
               AND deck_id IN (SELECT id FROM decks WHERE deleted = 0)",
            params![id.0, now.ms],
        )?;
        if changed == 0 { Err(Error::NotFound) } else { Ok(()) }
    }

    pub fn card(&self, id: &CardId) -> Result<Card> {
        self.db
            .query_row(
                &format!("SELECT {CARD_COLUMNS} FROM cards c WHERE c.id = ?1 AND c.deleted = 0"),
                [&id.0],
                card_from_row,
            )
            .optional()?
            .ok_or(Error::NotFound)
    }

    /// The deck's own cards, drafts included, oldest first.
    pub fn cards_in_deck(&self, deck: &DeckId) -> Result<Vec<Card>> {
        let mut stmt = self.db.prepare(&format!(
            "SELECT {CARD_COLUMNS} FROM cards c
             WHERE c.deck_id = ?1 AND c.deleted = 0 ORDER BY c.created_ms, c.id"
        ))?;
        let rows = stmt.query_map([&deck.0], card_from_row)?;
        Ok(rows.collect::<rusqlite::Result<_>>()?)
    }

    /// What a session started now would show, before any answer: cards due now or brought back
    /// early, and new cards within today's limit. `scope = None` means all decks.
    pub fn ready_counts(&self, scope: Option<&DeckId>, now: Now) -> Result<StudyCounts> {
        let due: i64 = self.db.query_row(
            &format!(
                "{SCOPE_CTE}
                 SELECT COUNT(*) FROM cards c JOIN schedules s ON s.card_id = c.id
                 WHERE {STUDYABLE} AND c.deck_id IN scope
                   AND (s.due_ms <= ?2 OR (s.due_ms <= ?3 AND {BROUGHT_BACK_EARLY}))"
            ),
            params![scope.map(|d| &d.0), now.ms, now.ms + LEARN_AHEAD_MS, now.day_start()],
            |r| r.get(0),
        )?;
        Ok(StudyCounts { due: due as u32, new: self.study_counts(scope, now)?.new })
    }

    /// Counts for the rest of today; `scope = None` means all decks.
    pub fn study_counts(&self, scope: Option<&DeckId>, now: Now) -> Result<StudyCounts> {
        let scope = scope.map(|d| &d.0);
        let due: i64 = self.db.query_row(
            &format!(
                "{SCOPE_CTE}
                 SELECT COUNT(*) FROM cards c JOIN schedules s ON s.card_id = c.id
                 WHERE {STUDYABLE} AND c.deck_id IN scope AND s.due_ms < ?2"
            ),
            params![scope, now.next_day_start()],
            |r| r.get(0),
        )?;
        let available_new: i64 = self.db.query_row(
            &format!(
                "{SCOPE_CTE}
                 SELECT COUNT(*) FROM cards c LEFT JOIN schedules s ON s.card_id = c.id
                 WHERE {STUDYABLE} AND c.deck_id IN scope AND s.card_id IS NULL"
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
        self.pick(scope, None, now)
    }

    /// The card `next_card` would show once `shown` is answered and not due again: what a
    /// front end draws underneath the card on screen. A guess, since a Forgot can bring `shown`
    /// straight back; `next_card` after answering has the last word.
    pub fn next_card_after(&self, scope: Option<&DeckId>, shown: &CardId, now: Now) -> Result<Option<Card>> {
        self.pick(scope, Some(shown), now)
    }

    /// `skip` is left out, and counts against today's new-card limit when it is new.
    fn pick(&self, scope: Option<&DeckId>, skip: Option<&CardId>, now: Now) -> Result<Option<Card>> {
        let scope = scope.map(|d| &d.0);
        let skip = skip.map(|c| &c.0);
        if let Some(card) = self.next_due_before(scope, skip, now.ms, None)? {
            return Ok(Some(card));
        }
        let skipped_new: i64 = match skip {
            Some(id) => {
                self.db
                    .query_row("SELECT NOT EXISTS (SELECT 1 FROM schedules WHERE card_id = ?1)", [id], |r| r.get(0))?
            }
            None => 0,
        };
        if self.new_remaining_today(now)? - skipped_new > 0 {
            let new = self
                .db
                .query_row(
                    &format!(
                        "{SCOPE_CTE}
                         SELECT {CARD_COLUMNS}
                         FROM cards c LEFT JOIN schedules s ON s.card_id = c.id
                         WHERE {STUDYABLE} AND c.deck_id IN scope AND s.card_id IS NULL
                           AND (?2 IS NULL OR c.id <> ?2)
                         ORDER BY c.created_ms, c.id LIMIT 1"
                    ),
                    params![scope, skip],
                    card_from_row,
                )
                .optional()?;
            if new.is_some() {
                return Ok(new);
            }
        }
        self.next_due_before(scope, skip, now.ms + LEARN_AHEAD_MS, Some(now.day_start()))
    }

    /// Records an answer and returns its slot, through which it can later be changed or
    /// undone ([`Collection::regrade`]).
    pub fn answer(&mut self, card: &CardId, answer: Answer, now: Now) -> Result<ReviewId> {
        let previous = self.schedule(card)?;
        let schedule = self.scheduler.apply(previous.as_ref(), Review { answer, at: now })?;
        let slot = ReviewId(Uuid::now_v7().to_string());
        let tx = self.db.transaction()?;
        tx.execute(
            "INSERT INTO reviews (id, slot, card_id, answer, reviewed_ms, utc_offset_secs, created_ms)
             VALUES (?1, ?1, ?2, ?3, ?4, ?5, ?4)",
            params![slot.0, card.0, answer.to_db(), now.ms, now.utc_offset_secs],
        )?;
        store_schedule(&tx, card, Some(&schedule))?;
        tx.commit()?;
        Ok(slot)
    }

    /// Replaces the answer of a slot: `Some` changes the grade, `None` undoes the answer.
    /// The slot keeps its original time, so the card's schedule is replayed as if the new
    /// grade had been given then.
    pub fn regrade(&mut self, slot: &ReviewId, answer: Option<Answer>, now: Now) -> Result<()> {
        let original: Option<(String, i64, i32, i64)> = self
            .db
            .query_row(
                "SELECT card_id, reviewed_ms, utc_offset_secs,
                        (SELECT MAX(created_ms) FROM reviews WHERE slot = ?1)
                 FROM reviews WHERE id = ?1",
                [&slot.0],
                |r| Ok((r.get(0)?, r.get(1)?, r.get(2)?, r.get(3)?)),
            )
            .optional()?;
        let Some((card, reviewed_ms, offset, newest)) = original else { return Err(Error::NotFound) };
        // Strictly newer than every earlier row of the slot, even if this clock lags.
        let created_ms = now.ms.max(newest + 1);
        let card = CardId(card);
        let tx = self.db.transaction()?;
        tx.execute(
            "INSERT INTO reviews (id, slot, card_id, answer, reviewed_ms, utc_offset_secs, created_ms)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
            params![
                Uuid::now_v7().to_string(),
                slot.0,
                card.0,
                answer.map(Answer::to_db),
                reviewed_ms,
                offset,
                created_ms
            ],
        )?;
        let schedule = self.scheduler.replay(&reviews_of(&tx, &card)?)?;
        store_schedule(&tx, &card, schedule.as_ref())?;
        tx.commit()?;
        Ok(())
    }

    pub fn review_slot(&self, slot: &ReviewId) -> Result<ReviewSlot> {
        self.db
            .query_row(
                "SELECT card_id, answer FROM reviews WHERE slot = ?1
                 ORDER BY created_ms DESC, id DESC LIMIT 1",
                [&slot.0],
                |r| {
                    Ok(ReviewSlot {
                        card: CardId(r.get(0)?),
                        answer: r.get::<_, Option<i64>>(1)?.map(Answer::from_db),
                    })
                },
            )
            .optional()?
            .ok_or(Error::NotFound)
    }

    /// Undoes the most recent answer that still counts, on any device, and returns its card
    /// so the UI can show it again.
    pub fn undo_last_review(&mut self, now: Now) -> Result<Option<CardId>> {
        let last: Option<(String, String)> = self
            .db
            .query_row(
                "SELECT slot, card_id FROM graded_reviews
                 ORDER BY reviewed_ms DESC, slot DESC LIMIT 1",
                [],
                |r| Ok((r.get(0)?, r.get(1)?)),
            )
            .optional()?;
        let Some((slot, card)) = last else { return Ok(None) };
        self.regrade(&ReviewId(slot), None, now)?;
        Ok(Some(CardId(card)))
    }

    /// Stores a media file and returns its id; adding the same bytes again returns the same
    /// id and stores nothing new.
    ///
    /// # Errors
    /// [`Error::UnsupportedMedia`] for a format outside ADR 0007, [`Error::MediaTooLarge`]
    /// above [`crate::MAX_MEDIA_BYTES`].
    pub fn add_media(&self, bytes: &[u8], now: Now) -> Result<MediaId> {
        let media = Media::inspect(bytes)?;
        self.media.write(&media.id, bytes)?;
        self.db.execute(
            "INSERT OR IGNORE INTO media (id, kind, mime, size, width, height, created_ms)
             VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7)",
            params![
                media.id.as_str(),
                media.kind.to_db(),
                media.mime,
                media.size as i64,
                media.width,
                media.height,
                now.ms
            ],
        )?;
        Ok(media.id)
    }

    pub fn media(&self, id: &MediaId) -> Result<Media> {
        self.db
            .query_row(
                "SELECT kind, mime, size, width, height FROM media WHERE id = ?1",
                [id.as_str()],
                |r| {
                    Ok(Media {
                        id: id.clone(),
                        kind: MediaKind::from_db(&r.get::<_, String>(0)?),
                        mime: r.get(1)?,
                        size: r.get::<_, i64>(2)? as u64,
                        width: r.get(3)?,
                        height: r.get(4)?,
                    })
                },
            )
            .optional()?
            .ok_or(Error::NotFound)
    }

    /// The file of a medium, for front ends that load it themselves; `None` when the
    /// collection keeps media in memory or the file has not been downloaded yet.
    pub fn media_path(&self, id: &MediaId) -> Option<std::path::PathBuf> {
        self.media.path(id).filter(|p| p.is_file())
    }

    pub fn media_bytes(&self, id: &MediaId) -> Result<Vec<u8>> {
        self.media.read(id)
    }

    /// Trimmed text, the media list, the widths, the places, the pictures beside others and the
    /// borders as stored, after checking that every medium exists and every width is in
    /// [`PICTURE_WIDTHS`].
    fn checked(&self, side: &Side, is_front: bool) -> Result<(String, String, String, String, String, String)> {
        if is_front && side.is_empty() {
            return Err(Error::Empty("front"));
        }
        for id in &side.media {
            let known: bool = self.db.query_row(
                "SELECT EXISTS (SELECT 1 FROM media WHERE id = ?1)",
                [id.as_str()],
                |r| r.get(0),
            )?;
            if !known {
                return Err(Error::UnknownMedia(id.as_str().to_owned()));
            }
        }
        if let Some(width) = side.widths.values().find(|w| !PICTURE_WIDTHS.contains(w)) {
            return Err(Error::PictureWidth(*width));
        }
        let on_side = |map: &'_ BTreeMap<MediaId, u32>| {
            numbers_to_db(map.iter().filter(|(id, _)| side.media.contains(id)))
        };
        let beside: Vec<MediaId> = side.beside.iter().filter(|id| side.media.contains(id)).cloned().collect();
        Ok((
            side.text.trim().to_owned(),
            media_list_to_db(&side.media),
            on_side(&side.widths),
            on_side(&side.places),
            media_list_to_db(&beside),
            borders_to_db(side.borders.iter().filter(|(id, _)| side.media.contains(id))),
        ))
    }

    fn count_cards(&self, scope: Option<&DeckId>, condition: &str) -> Result<u32> {
        let count: i64 = self.db.query_row(
            &format!(
                "{SCOPE_CTE}
                 SELECT COUNT(*) FROM cards c WHERE {condition} AND c.deck_id IN scope"
            ),
            params![scope.map(|d| &d.0)],
            |r| r.get(0),
        )?;
        Ok(count as u32)
    }

    /// `early_since` (a study day's start) keeps to cards shown early by the learn-ahead rule:
    /// the latest answer is Forgot and it is the card's only Forgot since then.
    fn next_due_before(
        &self,
        scope: Option<&String>,
        skip: Option<&String>,
        before_ms: i64,
        early_since: Option<i64>,
    ) -> Result<Option<Card>> {
        Ok(self
            .db
            .query_row(
                &format!(
                    "{SCOPE_CTE}
                     SELECT {CARD_COLUMNS}
                     FROM cards c JOIN schedules s ON s.card_id = c.id
                     WHERE {STUDYABLE} AND c.deck_id IN scope AND s.due_ms <= ?2
                       AND (?3 IS NULL OR c.id <> ?3)
                       AND (?4 IS NULL OR {BROUGHT_BACK_EARLY})
                     ORDER BY s.due_ms, c.id LIMIT 1"
                ),
                params![scope, before_ms, skip, early_since],
                card_from_row,
            )
            .optional()?)
    }

    /// The new-card limit is global: a new card counts against the day on
    /// which it was first answered, whichever deck it was studied from.
    fn new_remaining_today(&self, now: Now) -> Result<i64> {
        let introduced: i64 = self.db.query_row(
            "SELECT COUNT(*) FROM (
                 SELECT card_id, MIN(reviewed_ms) AS first FROM graded_reviews GROUP BY card_id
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

/// The answers that count for a card, in the order they were given.
pub(crate) fn reviews_of(db: &Connection, card: &CardId) -> Result<Vec<Review>> {
    let mut stmt = db.prepare(
        "SELECT answer, reviewed_ms, utc_offset_secs FROM graded_reviews
         WHERE card_id = ?1 ORDER BY reviewed_ms, slot",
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

pub(crate) fn media_list_to_db(media: &[MediaId]) -> String {
    let ids: Vec<&str> = media.iter().map(MediaId::as_str).collect();
    serde_json::to_string(&ids).expect("a list of strings serialises")
}

pub(crate) fn media_list_from_db(json: &str) -> rusqlite::Result<Vec<MediaId>> {
    let invalid = |e: Box<dyn std::error::Error + Send + Sync>| {
        rusqlite::Error::FromSqlConversionFailure(0, rusqlite::types::Type::Text, e)
    };
    let ids: Vec<String> = serde_json::from_str(json).map_err(|e| invalid(Box::new(e)))?;
    ids.iter().map(|id| MediaId::parse(id).map_err(|e| invalid(Box::new(e)))).collect()
}

/// A width or place per media id as stored: a JSON object.
pub(crate) fn numbers_to_db<'a>(numbers: impl Iterator<Item = (&'a MediaId, &'a u32)>) -> String {
    let map: BTreeMap<&str, u32> = numbers.map(|(id, w)| (id.as_str(), *w)).collect();
    serde_json::to_string(&map).expect("a map of strings to numbers serialises")
}

pub(crate) fn numbers_from_db(json: &str) -> rusqlite::Result<BTreeMap<MediaId, u32>> {
    let invalid = |e: Box<dyn std::error::Error + Send + Sync>| {
        rusqlite::Error::FromSqlConversionFailure(0, rusqlite::types::Type::Text, e)
    };
    let map: BTreeMap<String, u32> = serde_json::from_str(json).map_err(|e| invalid(Box::new(e)))?;
    map.into_iter().map(|(id, w)| Ok((MediaId::parse(&id).map_err(|e| invalid(Box::new(e)))?, w))).collect()
}

/// A border per media id as stored: a JSON object of names.
pub(crate) fn borders_to_db<'a>(borders: impl Iterator<Item = (&'a MediaId, &'a PictureBorder)>) -> String {
    let map: BTreeMap<&str, &str> = borders.map(|(id, border)| (id.as_str(), border.as_str())).collect();
    serde_json::to_string(&map).expect("a map of strings serialises")
}

/// The names stored per media id, the ones this version does not know included.
pub(crate) fn border_names_from_db(json: &str) -> rusqlite::Result<BTreeMap<MediaId, String>> {
    let invalid = |e: Box<dyn std::error::Error + Send + Sync>| {
        rusqlite::Error::FromSqlConversionFailure(0, rusqlite::types::Type::Text, e)
    };
    let map: BTreeMap<String, String> = serde_json::from_str(json).map_err(|e| invalid(Box::new(e)))?;
    map.into_iter().map(|(id, name)| Ok((MediaId::parse(&id).map_err(|e| invalid(Box::new(e)))?, name))).collect()
}

fn card_from_row(r: &rusqlite::Row) -> rusqlite::Result<Card> {
    let side = |[text, media, widths, places, beside, borders]: [usize; 6]| -> rusqlite::Result<Side> {
        Ok(Side {
            text: r.get(text)?,
            media: media_list_from_db(&r.get::<_, String>(media)?)?,
            widths: numbers_from_db(&r.get::<_, String>(widths)?)?,
            places: numbers_from_db(&r.get::<_, String>(places)?)?,
            beside: media_list_from_db(&r.get::<_, String>(beside)?)?.into_iter().collect(),
            borders: border_names_from_db(&r.get::<_, String>(borders)?)?
                .into_iter()
                .filter_map(|(id, name)| Some((id, PictureBorder::parse(&name)?)))
                .collect(),
        })
    };
    Ok(Card {
        id: CardId(r.get(0)?),
        deck: DeckId(r.get(1)?),
        front: side([2, 3, 6, 8, 10, 12])?,
        back: side([4, 5, 7, 9, 11, 13])?,
    })
}

fn non_empty<'a>(value: &'a str, field: &'static str) -> Result<&'a str> {
    let trimmed = value.trim();
    if trimmed.is_empty() { Err(Error::Empty(field)) } else { Ok(trimmed) }
}
