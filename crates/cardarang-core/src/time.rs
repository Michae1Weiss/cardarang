pub const DAY_MS: i64 = 86_400_000;
const HOUR_MS: i64 = 3_600_000;

/// Study days roll over at 04:00 local time, so a late-night session still
/// counts as "today" and its cards don't all reappear an hour later.
const ROLLOVER_HOUR: i64 = 4;

/// A point in time as seen by the user: UTC milliseconds plus the local UTC
/// offset, which is needed to know where the study day begins.
#[derive(Clone, Copy, Debug, PartialEq, Eq)]
pub struct Now {
    pub ms: i64,
    pub utc_offset_secs: i32,
}

impl Now {
    pub fn new(ms: i64, utc_offset_secs: i32) -> Self {
        Self { ms, utc_offset_secs }
    }

    /// UTC milliseconds at which the current study day began.
    pub fn day_start(self) -> i64 {
        let offset_ms = i64::from(self.utc_offset_secs) * 1000;
        let shift = ROLLOVER_HOUR * HOUR_MS;
        let local = self.ms + offset_ms - shift;
        local.div_euclid(DAY_MS) * DAY_MS + shift - offset_ms
    }

    pub fn next_day_start(self) -> i64 {
        self.day_start() + DAY_MS
    }
}

#[cfg(test)]
mod tests {
    use super::*;

    const CET: i32 = 3600;

    /// 2026-11-23 00:00 UTC.
    const MIDNIGHT_UTC: i64 = 1_795_392_000_000;

    #[test]
    fn day_starts_at_four_local_time() {
        let noon_local = Now::new(MIDNIGHT_UTC + 11 * HOUR_MS, CET);
        assert_eq!(noon_local.day_start(), MIDNIGHT_UTC + 3 * HOUR_MS);
    }

    #[test]
    fn after_midnight_still_belongs_to_previous_day() {
        let two_am_local = Now::new(MIDNIGHT_UTC + HOUR_MS, CET);
        assert_eq!(two_am_local.day_start(), MIDNIGHT_UTC + 3 * HOUR_MS - DAY_MS);
    }

    #[test]
    fn rollover_instant_begins_new_day() {
        let four_am_local = Now::new(MIDNIGHT_UTC + 3 * HOUR_MS, CET);
        assert_eq!(four_am_local.day_start(), four_am_local.ms);
    }
}
