//! What the Progress page shows: answers per study day, cards coming up, the streak and how
//! many cards are new, learning and known. All of it is derived from reviews and schedules.

use std::collections::HashSet;

use rusqlite::params;

use crate::Result;
use crate::schedule::Answer;
use crate::collection::Collection;
use crate::time::{DAY_MS, Now};

/// A card whose interval reaches this many days is known; below it, learning.
pub const KNOWN_AFTER_DAYS: i64 = 21;

/// The answers of one study day.
#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct StudyDay {
    /// Every answer, new cards and same-day repeats included.
    pub answers: u32,
    /// Answers to cards last answered on an earlier study day: the ones that test memory.
    pub recalls: u32,
    /// Of `recalls`, the ones answered Knew.
    pub remembered: u32,
}

#[derive(Clone, Copy, Debug, Default, PartialEq, Eq)]
pub struct CardStages {
    /// Never answered.
    pub new: u32,
    /// Answered, with an interval under [`KNOWN_AFTER_DAYS`].
    pub learning: u32,
    pub known: u32,
}

#[derive(Clone, Debug, PartialEq, Eq)]
pub struct Progress {
    /// The last `past_days` study days, oldest first; the last one is today.
    pub days: Vec<StudyDay>,
    /// Cards due on each of the next `coming_days` study days, today first; today includes
    /// cards overdue. New cards are not counted.
    pub coming: Vec<u32>,
    /// Study days in a row with an answer, ending today, or yesterday while today has none.
    pub streak: u32,
    /// Studyable cards; drafts are left out.
    pub stages: CardStages,
}

impl Collection {
    /// Over all decks.
    pub fn progress(&self, now: Now, past_days: u32, coming_days: u32) -> Result<Progress> {
        let today = now.day_start();
        let mut days = vec![StudyDay::default(); past_days as usize];
        let mut studied = HashSet::new();

        // Each answer with the time of the card's answer before it, which tells a recall
        // (first answer of a later day) from a repeat within the same day.
        let mut stmt = self.db.prepare(
            "SELECT answer, reviewed_ms, utc_offset_secs,
                    LAG(reviewed_ms) OVER card_order, LAG(utc_offset_secs) OVER card_order
             FROM graded_reviews
             WINDOW card_order AS (PARTITION BY card_id ORDER BY reviewed_ms, slot)",
        )?;
        let rows = stmt.query_map([], |r| {
            Ok((
                r.get::<_, i64>(0)?,
                Now::new(r.get(1)?, r.get(2)?),
                r.get::<_, Option<i64>>(3)?.zip(r.get::<_, Option<i32>>(4)?),
            ))
        })?;
        for row in rows {
            let (answer, at, previous) = row?;
            let ago = days_between(at.day_start(), today);
            studied.insert(ago);
            if !(0..i64::from(past_days)).contains(&ago) {
                continue;
            }
            let day = &mut days[(i64::from(past_days) - 1 - ago) as usize];
            day.answers += 1;
            let recall = previous.is_some_and(|(ms, offset)| Now::new(ms, offset).day_start() < at.day_start());
            if recall {
                day.recalls += 1;
                if Answer::from_db(answer) == Answer::Knew {
                    day.remembered += 1;
                }
            }
        }

        let mut coming = vec![0; coming_days as usize];
        let mut stmt = self.db.prepare(&format!(
            "SELECT s.due_ms FROM schedules s JOIN cards c ON c.id = s.card_id
             WHERE {} AND s.due_ms < ?1",
            crate::collection::STUDYABLE
        ))?;
        let dues = stmt.query_map([today + i64::from(coming_days) * DAY_MS], |r| r.get::<_, i64>(0))?;
        for due in dues {
            let index = (due? - today).div_euclid(DAY_MS).max(0);
            coming[index as usize] += 1;
        }

        let first = i64::from(!studied.contains(&0));
        let streak = (first..).take_while(|ago| studied.contains(ago)).count() as u32;

        let stages = self.db.query_row(
            &format!(
                "SELECT COUNT(*) FILTER (WHERE s.card_id IS NULL),
                        COUNT(*) FILTER (WHERE s.due_ms - s.last_review_ms < ?1),
                        COUNT(*) FILTER (WHERE s.due_ms - s.last_review_ms >= ?1)
                 FROM cards c LEFT JOIN schedules s ON s.card_id = c.id
                 WHERE {}",
                crate::collection::STUDYABLE
            ),
            params![KNOWN_AFTER_DAYS * DAY_MS],
            |r| Ok(CardStages { new: r.get(0)?, learning: r.get(1)?, known: r.get(2)? }),
        )?;

        Ok(Progress { days, coming, streak, stages })
    }
}

/// Whole study days from `earlier` to `later`, both day starts. Rounded, as a day start moves
/// by an hour when the UTC offset changes.
fn days_between(earlier: i64, later: i64) -> i64 {
    (later - earlier + DAY_MS / 2).div_euclid(DAY_MS)
}
