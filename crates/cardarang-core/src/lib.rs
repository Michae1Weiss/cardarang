//! Platform-independent core of the flashcard app: decks, cards, media, FSRS scheduling,
//! storage and sync. Native front ends call into this and only draw.

mod collection;
mod markdown;
mod media;
mod schedule;
mod schema;
mod side;
mod stats;
mod sync;
mod time;

pub use collection::{Card, CardId, Collection, DECK_COLORS, Deck, DeckId, ReviewId, ReviewSlot, StudyCounts};
pub use markdown::{Block, ListMarker, RichText, Span, Style};
pub use media::{MAX_MEDIA_BYTES, Media, MediaId, MediaKind};
pub use schedule::{Answer, Review, Schedule, Scheduler};
pub use side::{PICTURE_WIDTHS, Part, PictureBorder, Side};
pub use stats::{CardStages, KNOWN_AFTER_DAYS, Progress, StudyDay};
pub use sync::{CardRow, ChangeSet, DeckRow, MediaRow, Pull, ReviewRow, SyncReport, SyncServer};
pub use time::Now;

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error("{0} must not be empty")]
    Empty(&'static str),
    #[error("not found")]
    NotFound,
    #[error("a deck cannot move into itself or one of its sub-decks")]
    DeckIntoItself,
    #[error("unknown deck colour {0:?}")]
    UnknownColor(String),
    #[error("a deck's symbol is one emoji")]
    SymbolTooLong,
    #[error("a picture is between 40 and 2000 points wide, not {0}")]
    PictureWidth(u32),
    #[error("unknown media {0}")]
    UnknownMedia(String),
    #[error("not a media id: {0:?}")]
    InvalidMediaId(String),
    #[error("unsupported media format")]
    UnsupportedMedia,
    #[error("media file of {0} bytes is larger than the limit")]
    MediaTooLarge(usize),
    #[error("media file does not match its id")]
    CorruptMedia,
    #[error("the collection was written by a newer version of the app (schema {0})")]
    NewerCollection(i32),
    #[error(transparent)]
    Database(#[from] rusqlite::Error),
    #[error(transparent)]
    Io(#[from] std::io::Error),
    #[error("scheduler: {0:?}")]
    Scheduler(fsrs::FSRSError),
}

impl From<fsrs::FSRSError> for Error {
    fn from(e: fsrs::FSRSError) -> Self {
        Error::Scheduler(e)
    }
}

pub type Result<T> = std::result::Result<T, Error>;
