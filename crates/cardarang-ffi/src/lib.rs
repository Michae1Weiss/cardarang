//! The core's API for Swift (and later Kotlin), through UniFFI: ids cross as strings, every
//! call that writes or depends on the date takes a `Now` from the caller's clock.
//! Holds no rules of its own; each method forwards to `cardarang_core::Collection`.
//! Rules: docs/adr/0009-apple-apps.md

use std::collections::HashMap;
use std::path::Path;
use std::sync::{Arc, Mutex, MutexGuard, PoisonError};

use cardarang_core as core;

uniffi::setup_scaffolding!();

#[derive(Debug, thiserror::Error, uniffi::Error)]
pub enum CardarangError {
    /// A required value was empty; `what` names it ("deck name", "card front").
    #[error("{what} must not be empty")]
    Empty { what: String },
    #[error("not found")]
    NotFound,
    #[error("a deck cannot move into itself or one of its sub-decks")]
    DeckIntoItself,
    #[error("unknown deck colour {color:?}")]
    UnknownColor { color: String },
    #[error("a deck's symbol is one emoji")]
    SymbolTooLong,
    #[error("a picture is between 40 and 2000 points wide")]
    PictureWidth,
    #[error("unknown media {id}")]
    UnknownMedia { id: String },
    #[error("not a media id: {id:?}")]
    InvalidMediaId { id: String },
    /// Not one of the image, audio or video formats of ADR 0007.
    #[error("unsupported media format")]
    UnsupportedMedia,
    #[error("media file of {bytes} bytes is larger than the limit")]
    MediaTooLarge { bytes: u64 },
    #[error("media file does not match its id")]
    CorruptMedia,
    /// A newer app version wrote the collection; this one must not touch it.
    #[error("the collection was written by a newer version of the app (schema {schema})")]
    NewerCollection { schema: i32 },
    /// Database, file system or scheduler failure; `message` is for logs, not for the user.
    #[error("{message}")]
    Internal { message: String },
}

impl From<core::Error> for CardarangError {
    fn from(e: core::Error) -> Self {
        match e {
            core::Error::Empty(what) => Self::Empty { what: what.to_owned() },
            core::Error::NotFound => Self::NotFound,
            core::Error::DeckIntoItself => Self::DeckIntoItself,
            core::Error::UnknownColor(color) => Self::UnknownColor { color },
            core::Error::SymbolTooLong => Self::SymbolTooLong,
            core::Error::PictureWidth(_) => Self::PictureWidth,
            core::Error::UnknownMedia(id) => Self::UnknownMedia { id },
            core::Error::InvalidMediaId(id) => Self::InvalidMediaId { id },
            core::Error::UnsupportedMedia => Self::UnsupportedMedia,
            core::Error::MediaTooLarge(bytes) => Self::MediaTooLarge { bytes: bytes as u64 },
            core::Error::CorruptMedia => Self::CorruptMedia,
            core::Error::NewerCollection(schema) => Self::NewerCollection { schema },
            e @ (core::Error::Database(_) | core::Error::Io(_) | core::Error::Scheduler(_)) => {
                Self::Internal { message: e.to_string() }
            }
        }
    }
}

type Result<T> = std::result::Result<T, CardarangError>;

/// The user's clock: UTC milliseconds and the local UTC offset, which places the study day.
#[derive(Clone, Copy, Debug, uniffi::Record)]
pub struct Now {
    pub ms: i64,
    pub utc_offset_secs: i32,
}

impl From<Now> for core::Now {
    fn from(now: Now) -> Self {
        core::Now::new(now.ms, now.utc_offset_secs)
    }
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum Answer {
    Forgot,
    Knew,
}

impl From<Answer> for core::Answer {
    fn from(answer: Answer) -> Self {
        match answer {
            Answer::Forgot => core::Answer::Forgot,
            Answer::Knew => core::Answer::Knew,
        }
    }
}

impl From<core::Answer> for Answer {
    fn from(answer: core::Answer) -> Self {
        match answer {
            core::Answer::Forgot => Answer::Forgot,
            core::Answer::Knew => Answer::Knew,
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct Deck {
    pub id: String,
    pub name: String,
    /// `None` for a top-level deck.
    pub parent: Option<String>,
    /// One of `deck_colors()`: chosen, or derived from the id.
    pub color: String,
    /// An emoji, such as a flag; empty shows the name's first letter.
    pub symbol: String,
}

/// The colours a deck can have, by name; the app draws each in its own way.
#[uniffi::export]
pub fn deck_colors() -> Vec<String> {
    core::DECK_COLORS.iter().map(|c| (*c).to_owned()).collect()
}

/// One side of a card: Markdown text and the ids of its media, in display order.
#[derive(Clone, Debug, Default, PartialEq, Eq, uniffi::Record)]
pub struct Side {
    pub text: String,
    pub media: Vec<String>,
    /// Pictures given a width, in points, by media id; the others show at their own size.
    #[uniffi(default)]
    pub widths: HashMap<String, u32>,
    /// How many paragraphs of the text come before a picture, by media id; the others come
    /// after the text (ADR 0015).
    #[uniffi(default)]
    pub places: HashMap<String, u32>,
    /// Pictures in a row with the picture before them rather than under it (ADR 0017).
    #[uniffi(default)]
    pub beside: Vec<String>,
    /// Pictures drawn with a border, by media id; the others have none (ADR 0018).
    #[uniffi(default)]
    pub borders: HashMap<String, PictureBorder>,
}

/// How a picture is set off from the page (ADR 0018).
#[derive(Clone, Copy, Debug, PartialEq, Eq, Hash, uniffi::Enum)]
pub enum PictureBorder {
    Shadow,
    Outline,
    /// A white mat around the picture, as a printed photo.
    Frame,
}

impl From<PictureBorder> for core::PictureBorder {
    fn from(border: PictureBorder) -> Self {
        match border {
            PictureBorder::Shadow => core::PictureBorder::Shadow,
            PictureBorder::Outline => core::PictureBorder::Outline,
            PictureBorder::Frame => core::PictureBorder::Frame,
        }
    }
}

impl From<core::PictureBorder> for PictureBorder {
    fn from(border: core::PictureBorder) -> Self {
        match border {
            core::PictureBorder::Shadow => PictureBorder::Shadow,
            core::PictureBorder::Outline => PictureBorder::Outline,
            core::PictureBorder::Frame => PictureBorder::Frame,
        }
    }
}

impl TryFrom<Side> for core::Side {
    type Error = CardarangError;

    fn try_from(side: Side) -> Result<Self> {
        let media = side.media.iter().map(|id| core::MediaId::parse(id)).collect::<core::Result<_>>()?;
        let numbers = |map: &HashMap<String, u32>| {
            map.iter().map(|(id, n)| Ok((core::MediaId::parse(id)?, *n))).collect::<core::Result<_>>()
        };
        let beside = side.beside.iter().map(|id| core::MediaId::parse(id)).collect::<core::Result<_>>()?;
        let borders = side
            .borders
            .iter()
            .map(|(id, border)| Ok((core::MediaId::parse(id)?, (*border).into())))
            .collect::<core::Result<_>>()?;
        Ok(core::Side {
            text: side.text,
            media,
            widths: numbers(&side.widths)?,
            places: numbers(&side.places)?,
            beside,
            borders,
        })
    }
}

impl From<core::Side> for Side {
    fn from(side: core::Side) -> Self {
        Side {
            text: side.text,
            media: side.media.iter().map(|id| id.as_str().to_owned()).collect(),
            widths: side.widths.iter().map(|(id, width)| (id.as_str().to_owned(), *width)).collect(),
            places: side.places.iter().map(|(id, place)| (id.as_str().to_owned(), *place)).collect(),
            beside: side.beside.iter().map(|id| id.as_str().to_owned()).collect(),
            borders: side.borders.iter().map(|(id, border)| (id.as_str().to_owned(), (*border).into())).collect(),
        }
    }
}

#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct Card {
    pub id: String,
    pub deck: String,
    pub front: Side,
    pub back: Side,
    /// No back yet: the card is kept but never studied.
    pub is_draft: bool,
}

impl From<core::Card> for Card {
    fn from(card: core::Card) -> Self {
        let is_draft = card.is_draft();
        Card { id: card.id.0, deck: card.deck.0, front: card.front.into(), back: card.back.into(), is_draft }
    }
}

/// Counts cover a deck and all of its sub-decks.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Record)]
pub struct StudyCounts {
    pub due: u32,
    pub new: u32,
}

/// The answers of one study day; `recalls` are answers to cards last seen on an earlier day,
/// `remembered` those of them answered Knew.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Record)]
pub struct StudyDay {
    pub answers: u32,
    pub recalls: u32,
    pub remembered: u32,
}

/// Studyable cards by stage: known from an interval of three weeks.
#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Record)]
pub struct CardStages {
    pub new: u32,
    pub learning: u32,
    pub known: u32,
}

#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct Progress {
    /// Oldest first; the last one is today.
    pub days: Vec<StudyDay>,
    /// Cards due per study day, today (with overdue cards) first.
    pub coming: Vec<u32>,
    pub streak: u32,
    pub stages: CardStages,
}

/// The answer that counts in a slot; `None` once it was undone.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct ReviewSlot {
    pub card: String,
    pub answer: Option<Answer>,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum MediaKind {
    Image,
    Audio,
    Video,
}

#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct Media {
    pub id: String,
    pub kind: MediaKind,
    pub mime: String,
    /// Bytes.
    pub size: u64,
    /// Pixels; `None` for audio and video.
    pub width: Option<u32>,
    pub height: Option<u32>,
}

impl From<core::Media> for Media {
    fn from(m: core::Media) -> Self {
        let kind = match m.kind {
            core::MediaKind::Image => MediaKind::Image,
            core::MediaKind::Audio => MediaKind::Audio,
            core::MediaKind::Video => MediaKind::Video,
        };
        Media { id: m.id.as_str().to_owned(), kind, mime: m.mime, size: m.size, width: m.width, height: m.height }
    }
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq, uniffi::Record)]
pub struct Style {
    pub bold: bool,
    pub italic: bool,
    pub underline: bool,
    pub strikethrough: bool,
    pub code: bool,
}

/// A run of text in one style; line breaks inside a block are `\n` in `text`.
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Record)]
pub struct Span {
    pub text: String,
    pub style: Style,
}

#[derive(Clone, Copy, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum ListMarker {
    Bullet,
    Number { value: u64 },
}

#[derive(Clone, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum Block {
    Paragraph { spans: Vec<Span> },
    /// Nested lists are flattened; `depth` 0 is the outermost.
    ListItem { marker: ListMarker, depth: u32, spans: Vec<Span> },
    Code { text: String },
}

fn spans(spans: Vec<core::Span>) -> Vec<Span> {
    spans
        .into_iter()
        .map(|s| {
            let core::Style { bold, italic, underline, strikethrough, code } = s.style;
            Span { text: s.text, style: Style { bold, italic, underline, strikethrough, code } }
        })
        .collect()
}

/// A piece of a side as it is shown and edited: text, never empty, or a picture (ADR 0015),
/// `beside` when it stands in a row with the picture right before it (ADR 0017).
#[derive(Clone, Debug, PartialEq, Eq, uniffi::Enum)]
pub enum SidePart {
    Text { text: String },
    Picture { id: String, width: Option<u32>, beside: bool, border: Option<PictureBorder> },
}

/// The side's text and pictures in the order they are shown.
#[uniffi::export]
pub fn side_parts(side: Side) -> Result<Vec<SidePart>> {
    let side = core::Side::try_from(side)?;
    Ok(side
        .parts()
        .into_iter()
        .map(|part| match part {
            core::Part::Text(text) => SidePart::Text { text },
            core::Part::Picture { id, width, beside, border } => {
                SidePart::Picture { id: id.as_str().to_owned(), width, beside, border: border.map(Into::into) }
            }
        })
        .collect())
}

/// The side made of `parts`, as `side_parts` gives them back.
#[uniffi::export]
pub fn side_from_parts(parts: Vec<SidePart>) -> Result<Side> {
    let parts = parts
        .into_iter()
        .map(|part| {
            Ok(match part {
                SidePart::Text { text } => core::Part::Text(text),
                SidePart::Picture { id, width, beside, border } => {
                    core::Part::Picture { id: core::MediaId::parse(&id)?, width, beside, border: border.map(Into::into) }
                }
            })
        })
        .collect::<core::Result<Vec<_>>>()?;
    Ok(core::Side::from_parts(&parts).into())
}

/// Card text as the blocks every front end draws (ADR 0007).
#[uniffi::export]
pub fn parse_markdown(text: String) -> Vec<Block> {
    core::RichText::parse(&text)
        .blocks
        .into_iter()
        .map(|block| match block {
            core::Block::Paragraph(s) => Block::Paragraph { spans: spans(s) },
            core::Block::ListItem { marker, depth, spans: s } => Block::ListItem {
                marker: match marker {
                    core::ListMarker::Bullet => ListMarker::Bullet,
                    core::ListMarker::Number(value) => ListMarker::Number { value },
                },
                depth,
                spans: spans(s),
            },
            core::Block::Code(text) => Block::Code { text },
        })
        .collect()
}

/// A collection and its media folder; not `Collection`, which in Swift would shadow the
/// standard protocol. Calls are serialised by a lock and may block on SQLite, so callers keep
/// them off the main thread.
#[derive(uniffi::Object)]
pub struct CardCollection {
    inner: Mutex<core::Collection>,
}

#[uniffi::export]
impl CardCollection {
    /// Opens or creates the collection at `path`; its media live in `media/` beside it.
    #[uniffi::constructor]
    pub fn open(path: String) -> Result<Arc<Self>> {
        Ok(Self::wrap(core::Collection::open(Path::new(&path))?))
    }

    /// A collection that lives only in memory, media included: for previews and tests.
    #[uniffi::constructor]
    pub fn open_in_memory() -> Result<Arc<Self>> {
        Ok(Self::wrap(core::Collection::open_in_memory()?))
    }

    /// Changes whenever another process commits to the collection; poll it to redraw.
    pub fn data_version(&self) -> Result<i64> {
        Ok(self.lock().data_version()?)
    }

    pub fn decks(&self) -> Result<Vec<Deck>> {
        let decks = self.lock().decks()?;
        Ok(decks
            .into_iter()
            .map(|d| Deck { id: d.id.0, name: d.name, parent: d.parent.map(|p| p.0), color: d.color, symbol: d.symbol })
            .collect())
    }

    pub fn create_deck(&self, name: String, parent: Option<String>, now: Now) -> Result<String> {
        let parent = parent.map(core::DeckId);
        Ok(self.lock().create_deck(&name, parent.as_ref(), now.into())?.0)
    }

    pub fn rename_deck(&self, id: String, name: String, now: Now) -> Result<()> {
        Ok(self.lock().rename_deck(&core::DeckId(id), &name, now.into())?)
    }

    /// `color` one of `deck_colors()`, `symbol` an emoji or empty.
    pub fn set_deck_style(&self, id: String, color: String, symbol: String, now: Now) -> Result<()> {
        Ok(self.lock().set_deck_style(&core::DeckId(id), &color, &symbol, now.into())?)
    }

    /// Puts the deck, with its sub-decks and cards, under `parent`; `None` makes it top-level.
    pub fn move_deck(&self, id: String, parent: Option<String>, now: Now) -> Result<()> {
        let parent = parent.map(core::DeckId);
        Ok(self.lock().move_deck(&core::DeckId(id), parent.as_ref(), now.into())?)
    }

    /// Deletes the deck, its sub-decks and their cards.
    pub fn delete_deck(&self, id: String, now: Now) -> Result<()> {
        Ok(self.lock().delete_deck(&core::DeckId(id), now.into())?)
    }

    /// `scope` `None` counts the whole collection.
    pub fn card_count(&self, scope: Option<String>) -> Result<u32> {
        Ok(self.lock().card_count(scope.map(core::DeckId).as_ref())?)
    }

    pub fn draft_count(&self, scope: Option<String>) -> Result<u32> {
        Ok(self.lock().draft_count(scope.map(core::DeckId).as_ref())?)
    }

    pub fn reviewed_today(&self, now: Now) -> Result<u32> {
        Ok(self.lock().reviewed_today(now.into())?)
    }

    /// Over all decks: the last `past_days` study days and the next `coming_days`.
    pub fn progress(&self, now: Now, past_days: u32, coming_days: u32) -> Result<Progress> {
        let p = self.lock().progress(now.into(), past_days, coming_days)?;
        let s = p.stages;
        Ok(Progress {
            days: p
                .days
                .into_iter()
                .map(|d| StudyDay { answers: d.answers, recalls: d.recalls, remembered: d.remembered })
                .collect(),
            coming: p.coming,
            streak: p.streak,
            stages: CardStages { new: s.new, learning: s.learning, known: s.known },
        })
    }

    /// A card with an empty back is stored as a draft.
    pub fn add_card(&self, deck: String, front: Side, back: Side, now: Now) -> Result<String> {
        let (front, back) = (front.try_into()?, back.try_into()?);
        Ok(self.lock().add_card(&core::DeckId(deck), &front, &back, now.into())?.0)
    }

    pub fn update_card(&self, id: String, front: Side, back: Side, now: Now) -> Result<()> {
        let (front, back) = (front.try_into()?, back.try_into()?);
        Ok(self.lock().update_card(&core::CardId(id), &front, &back, now.into())?)
    }

    pub fn move_card(&self, id: String, deck: String, now: Now) -> Result<()> {
        Ok(self.lock().move_card(&core::CardId(id), &core::DeckId(deck), now.into())?)
    }

    pub fn delete_card(&self, id: String, now: Now) -> Result<()> {
        Ok(self.lock().delete_card(&core::CardId(id), now.into())?)
    }

    /// Cards deleted at `since_ms` or later whose deck still exists, the latest deletion first.
    pub fn deleted_cards(&self, since_ms: i64) -> Result<Vec<Card>> {
        Ok(self.lock().deleted_cards(since_ms)?.into_iter().map(Card::from).collect())
    }

    pub fn restore_card(&self, id: String, now: Now) -> Result<()> {
        Ok(self.lock().restore_card(&core::CardId(id), now.into())?)
    }

    pub fn card(&self, id: String) -> Result<Card> {
        Ok(self.lock().card(&core::CardId(id))?.into())
    }

    pub fn cards_in_deck(&self, deck: String) -> Result<Vec<Card>> {
        let cards = self.lock().cards_in_deck(&core::DeckId(deck))?;
        Ok(cards.into_iter().map(Card::from).collect())
    }

    /// What a session started now would show; `study_counts` counts the rest of today.
    pub fn ready_counts(&self, scope: Option<String>, now: Now) -> Result<StudyCounts> {
        let counts = self.lock().ready_counts(scope.map(core::DeckId).as_ref(), now.into())?;
        Ok(StudyCounts { due: counts.due, new: counts.new })
    }

    pub fn study_counts(&self, scope: Option<String>, now: Now) -> Result<StudyCounts> {
        let counts = self.lock().study_counts(scope.map(core::DeckId).as_ref(), now.into())?;
        Ok(StudyCounts { due: counts.due, new: counts.new })
    }

    /// `None` when nothing is left to study in `scope` today.
    pub fn next_card(&self, scope: Option<String>, now: Now) -> Result<Option<Card>> {
        Ok(self.lock().next_card(scope.map(core::DeckId).as_ref(), now.into())?.map(Card::from))
    }

    /// The card to draw underneath `shown`: what `next_card` would show once `shown` is
    /// answered and not due again. A guess; `next_card` after answering has the last word.
    pub fn next_card_after(&self, scope: Option<String>, shown: String, now: Now) -> Result<Option<Card>> {
        let card = self.lock().next_card_after(scope.map(core::DeckId).as_ref(), &core::CardId(shown), now.into())?;
        Ok(card.map(Card::from))
    }

    /// Returns the slot of this answer, for `regrade` and `review_slot` when going back.
    pub fn answer(&self, card: String, answer: Answer, now: Now) -> Result<String> {
        Ok(self.lock().answer(&core::CardId(card), answer.into(), now.into())?.0)
    }

    /// Replaces the answer in `slot`; `None` undoes it.
    pub fn regrade(&self, slot: String, answer: Option<Answer>, now: Now) -> Result<()> {
        Ok(self.lock().regrade(&core::ReviewId(slot), answer.map(Into::into), now.into())?)
    }

    pub fn review_slot(&self, slot: String) -> Result<ReviewSlot> {
        let slot = self.lock().review_slot(&core::ReviewId(slot))?;
        Ok(ReviewSlot { card: slot.card.0, answer: slot.answer.map(Into::into) })
    }

    /// Undoes the latest answer and returns its card; `None` when there is nothing to undo.
    pub fn undo_last_review(&self, now: Now) -> Result<Option<String>> {
        Ok(self.lock().undo_last_review(now.into())?.map(|id| id.0))
    }

    /// Stores a picture, sound or video once and returns its id, to be listed in a `Side`.
    pub fn add_media(&self, bytes: Vec<u8>, now: Now) -> Result<String> {
        Ok(self.lock().add_media(&bytes, now.into())?.as_str().to_owned())
    }

    pub fn media(&self, id: String) -> Result<Media> {
        Ok(self.lock().media(&core::MediaId::parse(&id)?)?.into())
    }

    /// The file to hand to the image or audio player; `None` for an in-memory collection.
    pub fn media_path(&self, id: String) -> Result<Option<String>> {
        let id = core::MediaId::parse(&id)?;
        Ok(self.lock().media_path(&id).map(|p| p.to_string_lossy().into_owned()))
    }

    pub fn media_bytes(&self, id: String) -> Result<Vec<u8>> {
        Ok(self.lock().media_bytes(&core::MediaId::parse(&id)?)?)
    }
}

impl CardCollection {
    fn wrap(collection: core::Collection) -> Arc<Self> {
        Arc::new(Self { inner: Mutex::new(collection) })
    }

    /// A panic in an earlier call poisons the lock. Every core write is one statement or one
    /// transaction, rolled back when unwound, so the collection is still consistent.
    fn lock(&self) -> MutexGuard<'_, core::Collection> {
        self.inner.lock().unwrap_or_else(PoisonError::into_inner)
    }
}
