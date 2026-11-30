use cardarang_core::{Answer, CardStages, Collection, Now, Side, StudyDay};

const CET: i32 = 3600;
const MINUTE: i64 = 60_000;
const DAY: i64 = 86_400_000;
/// 2026-11-23 08:00 CET.
const MORNING: i64 = 1_795_417_200_000;

fn at(ms: i64) -> Now {
    Now::new(ms, CET)
}

fn collection_with(cards: &[(&str, &str)]) -> (Collection, Vec<cardarang_core::CardId>) {
    let col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("German", None, at(MORNING)).unwrap();
    let ids = cards
        .iter()
        .map(|(front, back)| col.add_card(&deck, &Side::text(*front), &Side::text(*back), at(MORNING)).unwrap())
        .collect();
    (col, ids)
}

#[test]
fn an_empty_collection_has_no_progress() {
    let (col, _) = collection_with(&[]);
    let progress = col.progress(at(MORNING), 7, 7).unwrap();
    assert_eq!(progress.days, vec![StudyDay::default(); 7]);
    assert_eq!(progress.coming, vec![0; 7]);
    assert_eq!(progress.streak, 0);
    assert_eq!(progress.stages, CardStages::default());
}

#[test]
fn answers_count_on_their_study_day_and_only_later_days_test_memory() {
    let (mut col, cards) = collection_with(&[("danke", "thank you"), ("bitte", "please")]);
    col.answer(&cards[0], Answer::Forgot, at(MORNING)).unwrap();
    col.answer(&cards[0], Answer::Knew, at(MORNING + 15 * MINUTE)).unwrap();
    col.answer(&cards[1], Answer::Knew, at(MORNING + 16 * MINUTE)).unwrap();
    // Two days later, at 01:00 local time: still the study day before.
    let late = MORNING + 2 * DAY + 17 * 60 * MINUTE;
    col.answer(&cards[0], Answer::Knew, at(late)).unwrap();
    col.answer(&cards[1], Answer::Forgot, at(late + MINUTE)).unwrap();

    let progress = col.progress(at(MORNING + 3 * DAY), 4, 1).unwrap();
    assert_eq!(
        progress.days,
        vec![
            StudyDay { answers: 3, recalls: 0, remembered: 0 },
            StudyDay::default(),
            StudyDay { answers: 2, recalls: 2, remembered: 1 },
            StudyDay::default(),
        ]
    );
}

#[test]
fn an_undone_answer_is_not_counted() {
    let (mut col, cards) = collection_with(&[("danke", "thank you")]);
    col.answer(&cards[0], Answer::Knew, at(MORNING)).unwrap();
    col.undo_last_review(at(MORNING + MINUTE)).unwrap();
    assert_eq!(col.progress(at(MORNING), 1, 1).unwrap().days, vec![StudyDay::default()]);
}

#[test]
fn the_streak_counts_days_in_a_row_and_survives_until_today_ends() {
    let (mut col, cards) = collection_with(&[("danke", "thank you")]);
    for day in [0, 2, 3, 4] {
        col.answer(&cards[0], Answer::Knew, at(MORNING + day * DAY)).unwrap();
    }
    assert_eq!(col.progress(at(MORNING + 4 * DAY), 1, 1).unwrap().streak, 3);
    // The next morning, before studying: the streak still stands.
    assert_eq!(col.progress(at(MORNING + 5 * DAY), 1, 1).unwrap().streak, 3);
    assert_eq!(col.progress(at(MORNING + 6 * DAY), 1, 1).unwrap().streak, 0);
}

#[test]
fn coming_up_counts_due_cards_per_day_with_overdue_ones_today() {
    let (mut col, cards) = collection_with(&[("danke", "thank you"), ("bitte", "please"), ("hallo", "hello")]);
    for card in &cards {
        col.answer(card, Answer::Knew, at(MORNING)).unwrap();
    }
    let due_days: Vec<usize> = {
        let progress = col.progress(at(MORNING), 1, 60).unwrap();
        progress.coming.iter().enumerate().filter(|(_, n)| **n > 0).map(|(day, _)| day).collect()
    };
    let first = due_days[0];
    assert!(first >= 1, "a card known today is not due today");

    // Long after: every card overdue, all counted today.
    let later = col.progress(at(MORNING + (first as i64 + 10) * DAY), 1, 3).unwrap();
    assert_eq!(later.coming, vec![3, 0, 0]);
}

#[test]
fn stages_split_cards_by_interval_and_leave_drafts_out() {
    let (mut col, cards) = collection_with(&[("danke", "thank you"), ("bitte", "please"), ("hallo", "hello")]);
    let deck = col.decks().unwrap()[0].id.clone();
    col.add_card(&deck, &Side::text("die Ausrede"), &Side::text(""), at(MORNING)).unwrap();

    col.answer(&cards[0], Answer::Knew, at(MORNING)).unwrap();
    // Known again and again, a month apart, until its interval passes three weeks.
    let mut now = MORNING;
    for _ in 0..10 {
        col.answer(&cards[1], Answer::Knew, at(now)).unwrap();
        if col.progress(at(now), 1, 1).unwrap().stages.known == 1 {
            break;
        }
        now += 30 * DAY;
    }
    assert_eq!(col.progress(at(now), 1, 1).unwrap().stages, CardStages { new: 1, learning: 1, known: 1 });
}
