//! Sync: the client's `sync`, the server's `changes_since` / `accept_push`, and the merge
//! both sides share. Rows travel in a [`ChangeSet`], media files apart by their hash. No I/O:
//! the transport is behind [`SyncServer`].
//! Rules: docs/adr/0003-offline-first-sync.md, docs/adr/0007-content-model.md

use std::collections::{BTreeMap, BTreeSet};

use rusqlite::{OptionalExtension, params};
use serde::{Deserialize, Serialize};

use crate::collection::{
    CardId, Collection, PENDING, border_names_from_db, media_list_from_db, numbers_from_db, reviews_of, store_schedule,
};
use crate::media::{Media, MediaId};
use crate::{Error, Result};

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ChangeSet {
    pub decks: Vec<DeckRow>,
    pub cards: Vec<CardRow>,
    pub reviews: Vec<ReviewRow>,
    pub media: Vec<MediaRow>,
}

impl ChangeSet {
    pub fn len(&self) -> usize {
        self.decks.len() + self.cards.len() + self.reviews.len() + self.media.len()
    }

    pub fn is_empty(&self) -> bool {
        self.len() == 0
    }
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct DeckRow {
    pub id: String,
    pub name: String,
    pub parent_id: Option<String>,
    pub modified_ms: i64,
    pub deleted: bool,
    /// Empty for the default; absent in rows from before schema 3.
    #[serde(default)]
    pub color: String,
    #[serde(default)]
    pub symbol: String,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CardRow {
    pub id: String,
    pub deck_id: String,
    pub front: String,
    pub front_media: Vec<String>,
    pub back: String,
    pub back_media: Vec<String>,
    pub created_ms: i64,
    pub modified_ms: i64,
    pub deleted: bool,
    /// Picture widths by media id; absent in rows from before schema 4.
    #[serde(default)]
    pub front_widths: BTreeMap<String, u32>,
    #[serde(default)]
    pub back_widths: BTreeMap<String, u32>,
    /// Picture places by media id; absent in rows from before schema 5.
    #[serde(default)]
    pub front_places: BTreeMap<String, u32>,
    #[serde(default)]
    pub back_places: BTreeMap<String, u32>,
    /// Pictures beside the one before them; absent in rows from before schema 6.
    #[serde(default)]
    pub front_beside: Vec<String>,
    #[serde(default)]
    pub back_beside: Vec<String>,
    /// Picture borders by media id, by name; absent in rows from before schema 7.
    #[serde(default)]
    pub front_borders: BTreeMap<String, String>,
    #[serde(default)]
    pub back_borders: BTreeMap<String, String>,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReviewRow {
    pub id: String,
    pub slot: String,
    pub card_id: String,
    /// `None` undoes the slot's answer.
    pub answer: Option<i64>,
    pub reviewed_ms: i64,
    pub utc_offset_secs: i32,
    pub created_ms: i64,
}

/// A medium's description; its bytes travel through [`SyncServer::upload_media`] and
/// [`SyncServer::download_media`].
#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct MediaRow {
    pub id: String,
    pub kind: String,
    pub mime: String,
    pub size: i64,
    pub width: Option<u32>,
    pub height: Option<u32>,
    pub created_ms: i64,
}

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct Pull {
    pub changes: ChangeSet,
    /// The server's latest usn; the client asks for changes after it next time.
    pub usn: i64,
}

pub trait SyncServer {
    fn pull(&mut self, since_usn: i64) -> Result<Pull>;
    fn push(&mut self, changes: ChangeSet) -> Result<()>;
    /// The subset of `ids` whose files the server does not have.
    fn missing_media(&mut self, ids: &[MediaId]) -> Result<Vec<MediaId>>;
    fn upload_media(&mut self, id: &MediaId, bytes: &[u8]) -> Result<()>;
    /// # Errors
    /// [`Error::NotFound`] when the server has no file for `id`.
    fn download_media(&mut self, id: &MediaId) -> Result<Vec<u8>>;
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct SyncReport {
    pub pulled: usize,
    pub pushed: usize,
    pub files_downloaded: usize,
    pub files_uploaded: usize,
    /// Files this device knows of but neither has nor could download; tried again next time.
    pub files_missing: usize,
}

const LAST_PULL: &str = "last_pull_usn";
const SERVER_USN: &str = "server_usn";
const TABLES: [&str; 4] = ["decks", "cards", "reviews", "media"];

impl Collection {
    /// Pulls remote changes, merges them, fetches the files they need, then uploads local
    /// files and pushes local rows. Pulling first means a stale local edit can't overwrite a
    /// newer remote one on the server without first losing the merge here; files go up before
    /// the rows that name them, so no other device ever pulls a row whose file is missing.
    pub fn sync(&mut self, server: &mut impl SyncServer) -> Result<SyncReport> {
        let mut report = SyncReport::default();
        let pull = server.pull(self.meta(LAST_PULL)?.unwrap_or(0))?;
        self.merge(&pull.changes, pull.usn)?;
        self.set_meta(LAST_PULL, pull.usn)?;
        report.pulled = pull.changes.len();

        for id in self.media_without_files()? {
            match server.download_media(&id) {
                Ok(bytes) => {
                    self.store_media_file(&id, &bytes)?;
                    report.files_downloaded += 1;
                }
                Err(Error::NotFound) => report.files_missing += 1,
                Err(e) => return Err(e),
            }
        }

        let pending = self.pending_changes()?;
        let ids: Vec<MediaId> =
            pending.media.iter().map(|m| MediaId::parse(&m.id)).collect::<Result<_>>()?;
        for id in server.missing_media(&ids)? {
            server.upload_media(&id, &self.media.read(&id)?)?;
            report.files_uploaded += 1;
        }
        report.pushed = pending.len();
        if !pending.is_empty() {
            server.push(pending)?;
            self.mark_pushed()?;
        }
        Ok(report)
    }

    /// Server side: everything changed after `since_usn`.
    pub fn changes_since(&mut self, since_usn: i64) -> Result<Pull> {
        // Edits made on the server itself (e.g. through MCP) are still
        // pending; give them a usn so clients can pull them.
        if !self.pending_changes()?.is_empty() {
            let usn = self.next_server_usn()?;
            for table in TABLES {
                self.db.execute(
                    &format!("UPDATE {table} SET usn = ?1 WHERE usn = ?2"),
                    params![usn, PENDING],
                )?;
            }
        }
        Ok(Pull {
            changes: self.rows_where("usn > ?1", since_usn)?,
            usn: self.meta(SERVER_USN)?.unwrap_or(0),
        })
    }

    /// Server side: merges a client's push and returns the usn it was given.
    pub fn accept_push(&mut self, changes: &ChangeSet) -> Result<i64> {
        let usn = self.next_server_usn()?;
        self.merge(changes, usn)?;
        Ok(usn)
    }

    /// Server side: the subset of `ids` without a file here.
    pub fn missing_media_files(&self, ids: &[MediaId]) -> Vec<MediaId> {
        ids.iter().filter(|id| !self.media.has(id)).cloned().collect()
    }

    /// Stores a file received from another device, after checking it is the file its id
    /// names and in an accepted format.
    pub fn store_media_file(&self, id: &MediaId, bytes: &[u8]) -> Result<()> {
        if Media::inspect(bytes)?.id != *id {
            return Err(Error::CorruptMedia);
        }
        self.media.write(id, bytes)
    }

    pub fn pending_changes(&self) -> Result<ChangeSet> {
        self.rows_where("usn = ?1", PENDING)
    }

    fn media_without_files(&self) -> Result<Vec<MediaId>> {
        let ids: Vec<String> = self
            .db
            .prepare("SELECT id FROM media ORDER BY id")?
            .query_map([], |r| r.get(0))?
            .collect::<rusqlite::Result<_>>()?;
        let ids: Vec<MediaId> = ids.iter().map(|id| MediaId::parse(id)).collect::<Result<_>>()?;
        Ok(ids.into_iter().filter(|id| !self.media.has(id)).collect())
    }

    fn mark_pushed(&self) -> Result<()> {
        for table in TABLES {
            self.db
                .execute(&format!("UPDATE {table} SET usn = 0 WHERE usn = ?1"), [PENDING])?;
        }
        Ok(())
    }

    /// Applies remote rows, stamping the ones that win with `usn`. Local
    /// pending rows that lose are overwritten and so are never pushed.
    fn merge(&mut self, changes: &ChangeSet, usn: i64) -> Result<()> {
        for card in &changes.cards {
            for id in card.front_media.iter().chain(&card.back_media) {
                MediaId::parse(id)?;
            }
        }
        for media in &changes.media {
            MediaId::parse(&media.id)?;
        }

        let tx = self.db.transaction()?;
        // Rows may arrive child-before-parent; check references at commit.
        tx.execute_batch("PRAGMA defer_foreign_keys = ON")?;

        // Media rows describe immutable files: the first copy is as good as any.
        for m in &changes.media {
            tx.execute(
                "INSERT OR IGNORE INTO media (id, kind, mime, size, width, height, created_ms, usn)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                params![m.id, m.kind, m.mime, m.size, m.width, m.height, m.created_ms, usn],
            )?;
        }

        for deck in &changes.decks {
            let local: Option<DeckRow> = tx
                .query_row(
                    "SELECT id, name, parent_id, modified_ms, deleted, color, symbol FROM decks WHERE id = ?1",
                    [&deck.id],
                    deck_from_row,
                )
                .optional()?;
            if local.is_none_or(|l| deck_key(deck) > deck_key(&l)) {
                tx.execute(
                    "INSERT INTO decks (id, name, parent_id, modified_ms, deleted, usn, color, symbol)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
                     ON CONFLICT(id) DO UPDATE SET name = ?2, parent_id = ?3,
                         modified_ms = ?4, deleted = ?5, usn = ?6, color = ?7, symbol = ?8",
                    params![
                        deck.id,
                        deck.name,
                        deck.parent_id,
                        deck.modified_ms,
                        deck.deleted,
                        usn,
                        deck.color,
                        deck.symbol
                    ],
                )?;
            }
        }

        for card in &changes.cards {
            let local: Option<CardRow> = tx
                .query_row(
                    &format!("SELECT {CARD_ROW_COLUMNS} FROM cards WHERE id = ?1"),
                    [&card.id],
                    card_row_from_row,
                )
                .optional()?;
            if local.is_none_or(|l| card_key(card) > card_key(&l)) {
                tx.execute(
                    "INSERT INTO cards (id, deck_id, front, front_media, back, back_media,
                                        created_ms, modified_ms, deleted, usn, front_widths, back_widths,
                                        front_places, back_places, front_beside, back_beside, front_borders,
                                        back_borders)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8, ?9, ?10, ?11, ?12, ?13, ?14, ?15, ?16, ?17, ?18)
                     ON CONFLICT(id) DO UPDATE SET deck_id = ?2, front = ?3, front_media = ?4,
                         back = ?5, back_media = ?6, created_ms = ?7, modified_ms = ?8,
                         deleted = ?9, usn = ?10, front_widths = ?11, back_widths = ?12,
                         front_places = ?13, back_places = ?14, front_beside = ?15, back_beside = ?16,
                         front_borders = ?17, back_borders = ?18",
                    params![
                        card.id,
                        card.deck_id,
                        card.front,
                        json_list(&card.front_media),
                        card.back,
                        json_list(&card.back_media),
                        card.created_ms,
                        card.modified_ms,
                        card.deleted,
                        usn,
                        json_map(&card.front_widths),
                        json_map(&card.back_widths),
                        json_map(&card.front_places),
                        json_map(&card.back_places),
                        json_list(&card.front_beside),
                        json_list(&card.back_beside),
                        json_names(&card.front_borders),
                        json_names(&card.back_borders)
                    ],
                )?;
            }
        }

        let mut touched = BTreeSet::new();
        for review in &changes.reviews {
            let inserted = tx.execute(
                "INSERT OR IGNORE INTO reviews
                     (id, slot, card_id, answer, reviewed_ms, utc_offset_secs, created_ms, usn)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)",
                params![
                    review.id,
                    review.slot,
                    review.card_id,
                    review.answer,
                    review.reviewed_ms,
                    review.utc_offset_secs,
                    review.created_ms,
                    usn
                ],
            )?;
            if inserted > 0 {
                touched.insert(review.card_id.clone());
            }
        }
        for card in touched {
            let card = CardId(card);
            let schedule = self.scheduler.replay(&reviews_of(&tx, &card)?)?;
            store_schedule(&tx, &card, schedule.as_ref())?;
        }
        tx.commit()?;
        Ok(())
    }

    fn rows_where(&self, condition: &str, value: i64) -> Result<ChangeSet> {
        let decks = self
            .db
            .prepare(&format!(
                "SELECT id, name, parent_id, modified_ms, deleted, color, symbol FROM decks WHERE {condition}"
            ))?
            .query_map([value], deck_from_row)?
            .collect::<rusqlite::Result<_>>()?;
        let cards = self
            .db
            .prepare(&format!("SELECT {CARD_ROW_COLUMNS} FROM cards WHERE {condition}"))?
            .query_map([value], card_row_from_row)?
            .collect::<rusqlite::Result<_>>()?;
        let reviews = self
            .db
            .prepare(&format!(
                "SELECT id, slot, card_id, answer, reviewed_ms, utc_offset_secs, created_ms
                 FROM reviews WHERE {condition}"
            ))?
            .query_map([value], |r| {
                Ok(ReviewRow {
                    id: r.get(0)?,
                    slot: r.get(1)?,
                    card_id: r.get(2)?,
                    answer: r.get(3)?,
                    reviewed_ms: r.get(4)?,
                    utc_offset_secs: r.get(5)?,
                    created_ms: r.get(6)?,
                })
            })?
            .collect::<rusqlite::Result<_>>()?;
        let media = self
            .db
            .prepare(&format!(
                "SELECT id, kind, mime, size, width, height, created_ms FROM media WHERE {condition}"
            ))?
            .query_map([value], |r| {
                Ok(MediaRow {
                    id: r.get(0)?,
                    kind: r.get(1)?,
                    mime: r.get(2)?,
                    size: r.get(3)?,
                    width: r.get(4)?,
                    height: r.get(5)?,
                    created_ms: r.get(6)?,
                })
            })?
            .collect::<rusqlite::Result<_>>()?;
        Ok(ChangeSet { decks, cards, reviews, media })
    }

    fn next_server_usn(&self) -> Result<i64> {
        let usn = self.meta(SERVER_USN)?.unwrap_or(0) + 1;
        self.set_meta(SERVER_USN, usn)?;
        Ok(usn)
    }

    fn meta(&self, key: &str) -> Result<Option<i64>> {
        Ok(self
            .db
            .query_row("SELECT value FROM meta WHERE key = ?1", [key], |r| r.get(0))
            .optional()?)
    }

    fn set_meta(&self, key: &str, value: i64) -> Result<()> {
        self.db.execute(
            "INSERT INTO meta (key, value) VALUES (?1, ?2)
             ON CONFLICT(key) DO UPDATE SET value = ?2",
            params![key, value],
        )?;
        Ok(())
    }
}

const CARD_ROW_COLUMNS: &str =
    "id, deck_id, front, front_media, back, back_media, created_ms, modified_ms, deleted, front_widths, back_widths,
     front_places, back_places, front_beside, back_beside, front_borders, back_borders";

/// Last-writer-wins ordering. Ties on `modified_ms` fall back to the row's
/// content so that every device picks the same winner and none diverge.
fn deck_key(d: &DeckRow) -> (i64, bool, &str, Option<&str>, &str, &str) {
    (d.modified_ms, d.deleted, &d.name, d.parent_id.as_deref(), &d.color, &d.symbol)
}

#[allow(clippy::type_complexity)]
fn card_key(
    c: &CardRow,
) -> (i64, bool, &str, &str, &str, &[String], &[String], [&Numbers; 4], [&[String]; 2], [&Names; 2]) {
    (
        c.modified_ms,
        c.deleted,
        &c.front,
        &c.back,
        &c.deck_id,
        &c.front_media,
        &c.back_media,
        [&c.front_widths, &c.back_widths, &c.front_places, &c.back_places],
        [&c.front_beside, &c.back_beside],
        [&c.front_borders, &c.back_borders],
    )
}

/// Widths or places by media id.
type Numbers = BTreeMap<String, u32>;
/// Borders by media id.
type Names = BTreeMap<String, String>;

fn json_list(ids: &[String]) -> String {
    serde_json::to_string(ids).expect("a list of strings serialises")
}

fn json_names(names: &Names) -> String {
    serde_json::to_string(names).expect("a map of strings serialises")
}

fn json_map(numbers: &Numbers) -> String {
    serde_json::to_string(numbers).expect("a map of strings to numbers serialises")
}

fn deck_from_row(r: &rusqlite::Row) -> rusqlite::Result<DeckRow> {
    Ok(DeckRow {
        id: r.get(0)?,
        name: r.get(1)?,
        parent_id: r.get(2)?,
        modified_ms: r.get(3)?,
        deleted: r.get(4)?,
        color: r.get(5)?,
        symbol: r.get(6)?,
    })
}

fn card_row_from_row(r: &rusqlite::Row) -> rusqlite::Result<CardRow> {
    let ids = |json: String| -> rusqlite::Result<Vec<String>> {
        Ok(media_list_from_db(&json)?.iter().map(|id| id.as_str().to_owned()).collect())
    };
    let numbers = |json: String| -> rusqlite::Result<Numbers> {
        Ok(numbers_from_db(&json)?.into_iter().map(|(id, n)| (id.as_str().to_owned(), n)).collect())
    };
    let names = |json: String| -> rusqlite::Result<Names> {
        Ok(border_names_from_db(&json)?.into_iter().map(|(id, name)| (id.as_str().to_owned(), name)).collect())
    };
    Ok(CardRow {
        id: r.get(0)?,
        deck_id: r.get(1)?,
        front: r.get(2)?,
        front_media: ids(r.get(3)?)?,
        back: r.get(4)?,
        back_media: ids(r.get(5)?)?,
        created_ms: r.get(6)?,
        modified_ms: r.get(7)?,
        deleted: r.get(8)?,
        front_widths: numbers(r.get(9)?)?,
        back_widths: numbers(r.get(10)?)?,
        front_places: numbers(r.get(11)?)?,
        back_places: numbers(r.get(12)?)?,
        front_beside: ids(r.get(13)?)?,
        back_beside: ids(r.get(14)?)?,
        front_borders: names(r.get(15)?)?,
        back_borders: names(r.get(16)?)?,
    })
}
