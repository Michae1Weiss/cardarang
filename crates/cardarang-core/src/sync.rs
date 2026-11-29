//! Sync: the client's `sync`, the server's `changes_since` / `accept_push`, and the merge
//! both sides share. No I/O: the transport is behind [`SyncServer`].
//! Rules: docs/adr/0003-offline-first-sync.md

use std::collections::BTreeSet;

use rusqlite::{OptionalExtension, params};
use serde::{Deserialize, Serialize};

use crate::collection::{CardId, Collection, PENDING, reviews_of, store_schedule};
use crate::Result;

#[derive(Clone, Debug, Default, PartialEq, Eq, Serialize, Deserialize)]
pub struct ChangeSet {
    pub decks: Vec<DeckRow>,
    pub cards: Vec<CardRow>,
    pub reviews: Vec<ReviewRow>,
}

impl ChangeSet {
    pub fn len(&self) -> usize {
        self.decks.len() + self.cards.len() + self.reviews.len()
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
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct CardRow {
    pub id: String,
    pub deck_id: String,
    pub front: String,
    pub back: String,
    pub created_ms: i64,
    pub modified_ms: i64,
    pub deleted: bool,
}

#[derive(Clone, Debug, PartialEq, Eq, Serialize, Deserialize)]
pub struct ReviewRow {
    pub id: String,
    pub card_id: String,
    pub answer: i64,
    pub reviewed_ms: i64,
    pub utc_offset_secs: i32,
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
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct SyncReport {
    pub pulled: usize,
    pub pushed: usize,
}

const LAST_PULL: &str = "last_pull_usn";
const SERVER_USN: &str = "server_usn";

impl Collection {
    /// Pulls remote changes, merges them, then pushes local ones. Pulling
    /// first means a stale local edit can't overwrite a newer remote one on
    /// the server without first losing the merge here.
    pub fn sync(&mut self, server: &mut impl SyncServer) -> Result<SyncReport> {
        let pull = server.pull(self.meta(LAST_PULL)?.unwrap_or(0))?;
        self.merge(&pull.changes, pull.usn)?;
        self.set_meta(LAST_PULL, pull.usn)?;

        let pending = self.pending_changes()?;
        let pushed = pending.len();
        if !pending.is_empty() {
            server.push(pending)?;
            self.mark_pushed()?;
        }
        Ok(SyncReport { pulled: pull.changes.len(), pushed })
    }

    /// Server side: everything changed after `since_usn`.
    pub fn changes_since(&mut self, since_usn: i64) -> Result<Pull> {
        // Edits made on the server itself (e.g. through MCP) are still
        // pending; give them a usn so clients can pull them.
        if !self.pending_changes()?.is_empty() {
            let usn = self.next_server_usn()?;
            for table in ["decks", "cards", "reviews"] {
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

    pub fn pending_changes(&self) -> Result<ChangeSet> {
        self.rows_where("usn = ?1", PENDING)
    }

    fn mark_pushed(&self) -> Result<()> {
        for table in ["decks", "cards", "reviews"] {
            self.db
                .execute(&format!("UPDATE {table} SET usn = 0 WHERE usn = ?1"), [PENDING])?;
        }
        Ok(())
    }

    /// Applies remote rows, stamping the ones that win with `usn`. Local
    /// pending rows that lose are overwritten and so are never pushed.
    fn merge(&mut self, changes: &ChangeSet, usn: i64) -> Result<()> {
        let tx = self.db.transaction()?;
        // Rows may arrive child-before-parent; check references at commit.
        tx.execute_batch("PRAGMA defer_foreign_keys = ON")?;

        for deck in &changes.decks {
            let local: Option<DeckRow> = tx
                .query_row(
                    "SELECT id, name, parent_id, modified_ms, deleted FROM decks WHERE id = ?1",
                    [&deck.id],
                    deck_from_row,
                )
                .optional()?;
            if local.is_none_or(|l| deck_key(deck) > deck_key(&l)) {
                tx.execute(
                    "INSERT INTO decks (id, name, parent_id, modified_ms, deleted, usn)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6)
                     ON CONFLICT(id) DO UPDATE SET name = ?2, parent_id = ?3,
                         modified_ms = ?4, deleted = ?5, usn = ?6",
                    params![deck.id, deck.name, deck.parent_id, deck.modified_ms, deck.deleted, usn],
                )?;
            }
        }

        for card in &changes.cards {
            let local: Option<CardRow> = tx
                .query_row(
                    "SELECT id, deck_id, front, back, created_ms, modified_ms, deleted
                     FROM cards WHERE id = ?1",
                    [&card.id],
                    card_row_from_row,
                )
                .optional()?;
            if local.is_none_or(|l| card_key(card) > card_key(&l)) {
                tx.execute(
                    "INSERT INTO cards (id, deck_id, front, back, created_ms, modified_ms, deleted, usn)
                     VALUES (?1, ?2, ?3, ?4, ?5, ?6, ?7, ?8)
                     ON CONFLICT(id) DO UPDATE SET deck_id = ?2, front = ?3, back = ?4,
                         created_ms = ?5, modified_ms = ?6, deleted = ?7, usn = ?8",
                    params![
                        card.id,
                        card.deck_id,
                        card.front,
                        card.back,
                        card.created_ms,
                        card.modified_ms,
                        card.deleted,
                        usn
                    ],
                )?;
            }
        }

        let mut touched = BTreeSet::new();
        for review in &changes.reviews {
            let inserted = tx.execute(
                "INSERT OR IGNORE INTO reviews (id, card_id, answer, reviewed_ms, utc_offset_secs, usn)
                 VALUES (?1, ?2, ?3, ?4, ?5, ?6)",
                params![
                    review.id,
                    review.card_id,
                    review.answer,
                    review.reviewed_ms,
                    review.utc_offset_secs,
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
                "SELECT id, name, parent_id, modified_ms, deleted FROM decks WHERE {condition}"
            ))?
            .query_map([value], deck_from_row)?
            .collect::<rusqlite::Result<_>>()?;
        let cards = self
            .db
            .prepare(&format!(
                "SELECT id, deck_id, front, back, created_ms, modified_ms, deleted
                 FROM cards WHERE {condition}"
            ))?
            .query_map([value], card_row_from_row)?
            .collect::<rusqlite::Result<_>>()?;
        let reviews = self
            .db
            .prepare(&format!(
                "SELECT id, card_id, answer, reviewed_ms, utc_offset_secs
                 FROM reviews WHERE {condition}"
            ))?
            .query_map([value], |r| {
                Ok(ReviewRow {
                    id: r.get(0)?,
                    card_id: r.get(1)?,
                    answer: r.get(2)?,
                    reviewed_ms: r.get(3)?,
                    utc_offset_secs: r.get(4)?,
                })
            })?
            .collect::<rusqlite::Result<_>>()?;
        Ok(ChangeSet { decks, cards, reviews })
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

/// Last-writer-wins ordering. Ties on `modified_ms` fall back to the row's
/// content so that every device picks the same winner and none diverge.
fn deck_key(d: &DeckRow) -> (i64, bool, &str, Option<&str>) {
    (d.modified_ms, d.deleted, &d.name, d.parent_id.as_deref())
}

fn card_key(c: &CardRow) -> (i64, bool, &str, &str, &str) {
    (c.modified_ms, c.deleted, &c.front, &c.back, &c.deck_id)
}

fn deck_from_row(r: &rusqlite::Row) -> rusqlite::Result<DeckRow> {
    Ok(DeckRow {
        id: r.get(0)?,
        name: r.get(1)?,
        parent_id: r.get(2)?,
        modified_ms: r.get(3)?,
        deleted: r.get(4)?,
    })
}

fn card_row_from_row(r: &rusqlite::Row) -> rusqlite::Result<CardRow> {
    Ok(CardRow {
        id: r.get(0)?,
        deck_id: r.get(1)?,
        front: r.get(2)?,
        back: r.get(3)?,
        created_ms: r.get(4)?,
        modified_ms: r.get(5)?,
        deleted: r.get(6)?,
    })
}
