use cardarang_core::{Answer, Collection, Error, Now, StudyCounts};

const CET: i32 = 3600;
const MINUTE: i64 = 60_000;
const DAY: i64 = 86_400_000;
/// 2026-11-23 08:00 CET.
const MORNING: i64 = 1_795_417_200_000;

fn at(ms: i64) -> Now {
    Now::new(ms, CET)
}

#[test]
fn new_card_is_studied_then_disappears_when_known() {
    let mut col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("Japanese", None, at(MORNING)).unwrap();
    let card = col.add_card(&deck, "ありがとう", "Thank you", at(MORNING)).unwrap();

    assert_eq!(col.study_counts(None, at(MORNING)).unwrap(), StudyCounts { due: 0, new: 1 });
    let shown = col.next_card(None, at(MORNING)).unwrap().unwrap();
    assert_eq!(shown.id, card);
    assert_eq!(shown.back, "Thank you");

    col.answer(&card, Answer::Knew, at(MORNING)).unwrap();
    assert_eq!(col.next_card(None, at(MORNING + MINUTE)).unwrap(), None);
    assert_eq!(col.study_counts(None, at(MORNING)).unwrap().total(), 0);
}

#[test]
fn forgotten_card_comes_back_in_the_same_session() {
    let mut col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("Japanese", None, at(MORNING)).unwrap();
    let card = col.add_card(&deck, "すみません", "Excuse me", at(MORNING)).unwrap();

    col.answer(&card, Answer::Forgot, at(MORNING)).unwrap();
    let again = col.next_card(None, at(MORNING + 1000)).unwrap().unwrap();
    assert_eq!(again.id, card);
    assert_eq!(col.study_counts(None, at(MORNING)).unwrap(), StudyCounts { due: 1, new: 0 });
}

#[test]
fn known_card_is_due_again_on_a_later_day() {
    let mut col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("Facts", None, at(MORNING)).unwrap();
    let card = col.add_card(&deck, "Q", "A", at(MORNING)).unwrap();
    col.answer(&card, Answer::Knew, at(MORNING)).unwrap();

    let next = (1..60)
        .map(|d| MORNING + d * DAY)
        .find(|&t| col.next_card(None, at(t)).unwrap().is_some())
        .expect("card should come back within 60 days");
    assert!(next >= MORNING + DAY);
}

#[test]
fn new_cards_are_limited_per_day_across_decks() {
    let mut col = Collection::open_in_memory().unwrap();
    let a = col.create_deck("A", None, at(MORNING)).unwrap();
    let b = col.create_deck("B", None, at(MORNING)).unwrap();
    for i in 0..15 {
        col.add_card(&a, &format!("a{i}"), "x", at(MORNING)).unwrap();
        col.add_card(&b, &format!("b{i}"), "x", at(MORNING)).unwrap();
    }
    assert_eq!(col.study_counts(None, at(MORNING)).unwrap().new, 20);

    for _ in 0..15 {
        let card = col.next_card(Some(&a), at(MORNING)).unwrap().unwrap();
        col.answer(&card.id, Answer::Knew, at(MORNING)).unwrap();
    }
    assert_eq!(col.study_counts(Some(&b), at(MORNING)).unwrap().new, 5);

    let tomorrow = at(MORNING + DAY);
    assert_eq!(col.study_counts(Some(&b), tomorrow).unwrap().new, 15);
}

#[test]
fn studying_a_deck_includes_its_sub_decks_only() {
    let mut col = Collection::open_in_memory().unwrap();
    let lang = col.create_deck("Languages", None, at(MORNING)).unwrap();
    let ja = col.create_deck("Japanese", Some(&lang), at(MORNING)).unwrap();
    let other = col.create_deck("Other", None, at(MORNING)).unwrap();
    let nested = col.add_card(&ja, "猫", "cat", at(MORNING)).unwrap();
    col.add_card(&other, "elsewhere", "x", at(MORNING)).unwrap();

    assert_eq!(col.study_counts(Some(&lang), at(MORNING)).unwrap().new, 1);
    let shown = col.next_card(Some(&lang), at(MORNING)).unwrap().unwrap();
    assert_eq!(shown.id, nested);
    col.answer(&nested, Answer::Knew, at(MORNING)).unwrap();
    assert_eq!(col.next_card(Some(&lang), at(MORNING)).unwrap(), None);
}

#[test]
fn undo_makes_a_card_new_again() {
    let mut col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("D", None, at(MORNING)).unwrap();
    let card = col.add_card(&deck, "Q", "A", at(MORNING)).unwrap();
    col.answer(&card, Answer::Knew, at(MORNING)).unwrap();

    assert_eq!(col.undo_last_review().unwrap(), Some(card.clone()));
    assert_eq!(col.study_counts(None, at(MORNING)).unwrap(), StudyCounts { due: 0, new: 1 });
    assert_eq!(col.next_card(None, at(MORNING)).unwrap().unwrap().id, card);
    assert_eq!(col.undo_last_review().unwrap(), None);
}

#[test]
fn undo_restores_the_previous_schedule() {
    let mut col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("D", None, at(MORNING)).unwrap();
    let card = col.add_card(&deck, "Q", "A", at(MORNING)).unwrap();
    col.answer(&card, Answer::Forgot, at(MORNING)).unwrap();
    col.answer(&card, Answer::Knew, at(MORNING + 5 * MINUTE)).unwrap();
    assert_eq!(col.next_card(None, at(MORNING + 6 * MINUTE)).unwrap(), None);

    col.undo_last_review().unwrap();
    assert_eq!(col.next_card(None, at(MORNING + 6 * MINUTE)).unwrap().unwrap().id, card);
}

#[test]
fn deleted_cards_are_never_shown() {
    let col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("D", None, at(MORNING)).unwrap();
    let card = col.add_card(&deck, "Q", "A", at(MORNING)).unwrap();
    col.delete_card(&card, at(MORNING)).unwrap();

    assert_eq!(col.next_card(None, at(MORNING)).unwrap(), None);
    assert!(matches!(col.card(&card), Err(Error::NotFound)));
    assert!(col.cards_in_deck(&deck).unwrap().is_empty());
}

#[test]
fn editing_keeps_the_card_and_rejects_empty_fronts() {
    let col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("D", None, at(MORNING)).unwrap();
    let card = col.add_card(&deck, "  Q  ", " A ", at(MORNING)).unwrap();
    assert_eq!(col.card(&card).unwrap().front, "Q");

    col.update_card(&card, "Q2", "A2", at(MORNING)).unwrap();
    assert_eq!(col.card(&card).unwrap().back, "A2");
    assert!(matches!(col.add_card(&deck, "   ", "x", at(MORNING)), Err(Error::Empty("front"))));
    assert!(matches!(col.create_deck(" ", None, at(MORNING)), Err(Error::Empty("deck name"))));
}

#[test]
fn collection_persists_to_disk() {
    let dir = std::env::temp_dir().join(format!("cardarang-test-{}", std::process::id()));
    std::fs::create_dir_all(&dir).unwrap();
    let path = dir.join("collection.sqlite");
    let _ = std::fs::remove_file(&path);
    {
        let mut col = Collection::open(&path).unwrap();
        let deck = col.create_deck("D", None, at(MORNING)).unwrap();
        let card = col.add_card(&deck, "Q", "A", at(MORNING)).unwrap();
        col.answer(&card, Answer::Forgot, at(MORNING)).unwrap();
    }
    let col = Collection::open(&path).unwrap();
    assert_eq!(col.decks().unwrap().len(), 1);
    assert_eq!(col.study_counts(None, at(MORNING)).unwrap(), StudyCounts { due: 1, new: 0 });
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn deleting_a_deck_removes_sub_decks_and_cards() {
    let mut col = Collection::open_in_memory().unwrap();
    let lang = col.create_deck("Languages", None, at(MORNING)).unwrap();
    let ja = col.create_deck("Japanese", Some(&lang), at(MORNING)).unwrap();
    let keep = col.create_deck("Keep", None, at(MORNING)).unwrap();
    col.add_card(&ja, "猫", "cat", at(MORNING)).unwrap();
    col.add_card(&keep, "Q", "A", at(MORNING)).unwrap();
    assert_eq!(col.card_count(None).unwrap(), 2);
    assert_eq!(col.card_count(Some(&lang)).unwrap(), 1);

    col.delete_deck(&lang, at(MORNING)).unwrap();
    assert_eq!(col.decks().unwrap().len(), 1);
    assert_eq!(col.card_count(None).unwrap(), 1);
    assert_eq!(col.study_counts(None, at(MORNING)).unwrap().new, 1);
}

#[test]
fn renaming_and_counting_reviews_today() {
    let mut col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("Old", None, at(MORNING)).unwrap();
    col.rename_deck(&deck, "New", at(MORNING)).unwrap();
    assert_eq!(col.decks().unwrap()[0].name, "New");

    let card = col.add_card(&deck, "Q", "A", at(MORNING)).unwrap();
    col.answer(&card, Answer::Forgot, at(MORNING)).unwrap();
    col.answer(&card, Answer::Knew, at(MORNING + MINUTE)).unwrap();
    assert_eq!(col.reviewed_today(at(MORNING + MINUTE)).unwrap(), 2);
    assert_eq!(col.reviewed_today(at(MORNING + DAY)).unwrap(), 0);
}
