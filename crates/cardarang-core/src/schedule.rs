use fsrs::{FSRS, MemoryState};

use crate::Result;
use crate::time::{DAY_MS, Now};

/// Stored as FSRS grades 1 and 3, so Hard (2) and Easy (4) fit in without a migration.
/// Rules: docs/adr/0004-binary-grading.md
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub enum Answer {
    Forgot,
    Knew,
}

impl Answer {
    pub(crate) fn to_db(self) -> i64 {
        match self {
            Answer::Forgot => 1,
            Answer::Knew => 3,
        }
    }

    pub(crate) fn from_db(value: i64) -> Self {
        if value == 1 { Answer::Forgot } else { Answer::Knew }
    }
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Review {
    pub answer: Answer,
    pub at: Now,
}

#[derive(Clone, Copy, Debug, PartialEq)]
pub struct Schedule {
    pub memory: MemoryState,
    pub last_review_ms: i64,
    pub due_ms: i64,
}

pub struct Scheduler {
    fsrs: FSRS,
    desired_retention: f32,
}

impl Scheduler {
    pub fn new(desired_retention: f32) -> Self {
        Self { fsrs: FSRS::default(), desired_retention }
    }

    pub fn apply(&self, previous: Option<&Schedule>, review: Review) -> Result<Schedule> {
        let elapsed_days = previous
            .map(|s| (review.at.ms - s.last_review_ms).max(0) as f32 / DAY_MS as f32)
            .unwrap_or(0.0);
        let next = self.fsrs.next_states_with_elapsed_days(
            previous.map(|s| s.memory),
            self.desired_retention,
            elapsed_days,
        )?;
        let state = match review.answer {
            Answer::Forgot => next.again,
            Answer::Knew => next.good,
        };
        Ok(Schedule {
            memory: state.memory,
            last_review_ms: review.at.ms,
            due_ms: due_after(state.interval, review.at),
        })
    }

    /// Rebuilds a card's schedule from its full review history; `None` means
    /// the card is still new.
    pub fn replay(&self, reviews: &[Review]) -> Result<Option<Schedule>> {
        reviews.iter().try_fold(None, |previous, review| {
            self.apply(previous.as_ref(), *review).map(Some)
        })
    }
}

/// No answer schedules a card sooner than this: answers given seconds apart get intervals of
/// seconds from FSRS, which would show the card again at once, again and again.
/// Rules: docs/adr/0011-a-session-ends.md
const MIN_INTERVAL_MS: i64 = 10 * 60_000;

/// Sub-day intervals are exact (but at least [`MIN_INTERVAL_MS`]) so a forgotten card returns
/// within the session; longer ones snap to a day boundary so a card due "tomorrow" is
/// available all of tomorrow, not only from the hour it was last reviewed.
fn due_after(interval_days: f32, at: Now) -> i64 {
    if interval_days < 1.0 {
        at.ms + ((interval_days * DAY_MS as f32) as i64).max(MIN_INTERVAL_MS)
    } else {
        at.day_start() + interval_days.round() as i64 * DAY_MS
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const START: i64 = 1_795_417_200_000; // 2026-11-23 08:00 CET
    const CET: i32 = 3600;

    fn review(answer: Answer, ms: i64) -> Review {
        Review { answer, at: Now::new(ms, CET) }
    }

    #[test]
    fn forgotten_new_card_returns_within_minutes() {
        let s = Scheduler::new(0.9).apply(None, review(Answer::Forgot, START)).unwrap();
        assert!(s.due_ms > START && s.due_ms < START + 20 * 60_000, "due in {}ms", s.due_ms - START);
    }

    #[test]
    fn known_new_card_is_due_on_a_later_day_boundary() {
        let at = Now::new(START, CET);
        let s = Scheduler::new(0.9).apply(None, Review { answer: Answer::Knew, at }).unwrap();
        assert!(s.due_ms >= at.next_day_start());
        assert_eq!((s.due_ms - at.day_start()) % DAY_MS, 0);
    }

    #[test]
    fn knowing_a_card_again_grows_the_interval() {
        let scheduler = Scheduler::new(0.9);
        let first = scheduler.apply(None, review(Answer::Knew, START)).unwrap();
        let second = scheduler.apply(Some(&first), review(Answer::Knew, first.due_ms)).unwrap();
        assert!(second.due_ms - second.last_review_ms > first.due_ms - first.last_review_ms);
    }

    #[test]
    fn replay_matches_step_by_step_application() {
        let scheduler = Scheduler::new(0.9);
        let reviews = [
            review(Answer::Forgot, START),
            review(Answer::Knew, START + 5 * 60_000),
            review(Answer::Knew, START + 3 * DAY_MS),
        ];
        let mut step = None;
        for r in reviews {
            step = Some(scheduler.apply(step.as_ref(), r).unwrap());
        }
        assert_eq!(scheduler.replay(&reviews).unwrap(), step);
        assert_eq!(scheduler.replay(&[]).unwrap(), None);
    }
}
