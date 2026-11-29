//! Platform-independent core of the flashcard app: decks, cards, FSRS
//! scheduling and storage. Native front ends call into this and only draw.

mod collection;
mod schedule;
mod sync;
mod time;

pub use collection::{Card, CardId, Collection, Deck, DeckId, StudyCounts};
pub use schedule::{Answer, Review, Schedule, Scheduler};
pub use sync::{CardRow, ChangeSet, DeckRow, Pull, ReviewRow, SyncReport, SyncServer};
pub use time::Now;

#[derive(Debug, thiserror::Error)]
pub enum Error {
    #[error("{0} must not be empty")]
    Empty(&'static str),
    #[error("not found")]
    NotFound,
    #[error(transparent)]
    Database(#[from] rusqlite::Error),
    #[error("scheduler: {0:?}")]
    Scheduler(fsrs::FSRSError),
}

impl From<fsrs::FSRSError> for Error {
    fn from(e: fsrs::FSRSError) -> Self {
        Error::Scheduler(e)
    }
}

pub type Result<T> = std::result::Result<T, Error>;
