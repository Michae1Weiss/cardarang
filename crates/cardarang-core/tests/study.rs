use cardarang_core::{Answer, Collection, Error, MediaId, Now, Part, PictureBorder, Side, StudyCounts};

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
    let deck = col.create_deck("German", None, at(MORNING)).unwrap();
    let card = col.add_card(&deck, &Side::text("danke"), &Side::text("thank you"), at(MORNING)).unwrap();

    assert_eq!(col.study_counts(None, at(MORNING)).unwrap(), StudyCounts { due: 0, new: 1 });
    let shown = col.next_card(None, at(MORNING)).unwrap().unwrap();
    assert_eq!(shown.id, card);
    assert_eq!(shown.back.text, "thank you");

    col.answer(&card, Answer::Knew, at(MORNING)).unwrap();
    assert_eq!(col.next_card(None, at(MORNING + MINUTE)).unwrap(), None);
    assert_eq!(col.study_counts(None, at(MORNING)).unwrap().total(), 0);
}

#[test]
fn forgotten_card_comes_back_in_the_same_session() {
    let mut col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("German", None, at(MORNING)).unwrap();
    let card = col.add_card(&deck, &Side::text("Entschuldigung"), &Side::text("excuse me"), at(MORNING)).unwrap();

    col.answer(&card, Answer::Forgot, at(MORNING)).unwrap();
    let again = col.next_card(None, at(MORNING + 1000)).unwrap().unwrap();
    assert_eq!(again.id, card);
    assert_eq!(col.study_counts(None, at(MORNING)).unwrap(), StudyCounts { due: 1, new: 0 });
}

#[test]
fn a_card_known_after_a_lapse_waits_for_its_due_time() {
    let mut col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("German", None, at(MORNING)).unwrap();
    let card = col.add_card(&deck, &Side::text("danke"), &Side::text("thank you"), at(MORNING)).unwrap();

    col.answer(&card, Answer::Forgot, at(MORNING)).unwrap();
    assert_eq!(col.next_card(None, at(MORNING + 15_000)).unwrap().unwrap().id, card);
    col.answer(&card, Answer::Knew, at(MORNING + 15_000)).unwrap();

    // Due again within minutes, yet not shown early: the session ends instead.
    assert_eq!(col.next_card(None, at(MORNING + 20_000)).unwrap(), None);
    assert_eq!(col.study_counts(None, at(MORNING + 20_000)).unwrap().due, 1);
}

#[test]
fn a_session_ends_however_often_a_card_is_forgotten() {
    let mut col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("German", None, at(MORNING)).unwrap();
    let card = col.add_card(&deck, &Side::text("die Ausrede"), &Side::text("the excuse"), at(MORNING)).unwrap();

    col.answer(&card, Answer::Forgot, at(MORNING)).unwrap();
    // Back once, early, for a second try.
    assert_eq!(col.next_card(None, at(MORNING + 5_000)).unwrap().unwrap().id, card);
    col.answer(&card, Answer::Forgot, at(MORNING + 5_000)).unwrap();
    // Then it waits for its due time, and the session is over.
    assert_eq!(col.next_card(None, at(MORNING + 10_000)).unwrap(), None);
    assert_eq!(col.study_counts(None, at(MORNING + 10_000)).unwrap().due, 1);

    let due = (1..=20).map(|m| MORNING + m * MINUTE).find(|&t| col.next_card(None, at(t)).unwrap().is_some());
    assert!(due.is_some(), "the card comes back once it is due");
}

#[test]
fn ready_counts_hold_only_what_a_session_would_show_now() {
    let mut col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("German", None, at(MORNING)).unwrap();
    let lapsed = col.add_card(&deck, &Side::text("die Ausrede"), &Side::text("the excuse"), at(MORNING)).unwrap();
    let relearned = col.add_card(&deck, &Side::text("Feierabend"), &Side::text("after work"), at(MORNING)).unwrap();
    col.add_card(&deck, &Side::text("das Fernweh"), &Side::text("wanderlust"), at(MORNING)).unwrap();

    col.answer(&lapsed, Answer::Forgot, at(MORNING)).unwrap();
    col.answer(&relearned, Answer::Forgot, at(MORNING)).unwrap();
    col.answer(&relearned, Answer::Knew, at(MORNING + 5_000)).unwrap();

    // The first lapse is brought back early; the card known again waits; one card is new.
    let now = at(MORNING + 10_000);
    assert_eq!(col.ready_counts(None, now).unwrap(), StudyCounts { due: 1, new: 1 });
    assert_eq!(col.study_counts(None, now).unwrap(), StudyCounts { due: 2, new: 1 });

    let mut shown = 0;
    while let Some(card) = col.next_card(None, now).unwrap() {
        col.answer(&card.id, Answer::Knew, now).unwrap();
        shown += 1;
    }
    assert_eq!(shown, 2);
    assert_eq!(col.ready_counts(None, now).unwrap().total(), 0);
}

#[test]
fn known_card_is_due_again_on_a_later_day() {
    let mut col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("Facts", None, at(MORNING)).unwrap();
    let card = col.add_card(&deck, &Side::text("Q"), &Side::text("A"), at(MORNING)).unwrap();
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
        col.add_card(&a, &Side::text(format!("a{i}")), &Side::text("x"), at(MORNING)).unwrap();
        col.add_card(&b, &Side::text(format!("b{i}")), &Side::text("x"), at(MORNING)).unwrap();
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
fn the_card_underneath_is_the_one_shown_after_answering() {
    let mut col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("German", None, at(MORNING)).unwrap();
    let old = col.add_card(&deck, &Side::text("die Ausrede"), &Side::text("the excuse"), at(MORNING)).unwrap();
    col.answer(&old, Answer::Knew, at(MORNING)).unwrap();
    let first = col.add_card(&deck, &Side::text("Feierabend"), &Side::text("after work"), at(MORNING)).unwrap();
    let second = col.add_card(&deck, &Side::text("das Fernweh"), &Side::text("wanderlust"), at(MORNING)).unwrap();

    // A month later the known card is due, and due cards come before new ones.
    let later = at(MORNING + 30 * DAY);
    let shown = col.next_card(None, later).unwrap().unwrap();
    assert_eq!(shown.id, old);
    let underneath = col.next_card_after(None, &shown.id, later).unwrap().unwrap();
    assert_eq!(underneath.id, first);
    col.answer(&shown.id, Answer::Knew, later).unwrap();
    assert_eq!(col.next_card(None, later).unwrap().unwrap().id, first);

    assert_eq!(col.next_card_after(None, &first, later).unwrap().unwrap().id, second);
    col.answer(&first, Answer::Knew, later).unwrap();
    assert_eq!(col.next_card(None, later).unwrap().unwrap().id, second);
    assert_eq!(col.next_card_after(None, &second, later).unwrap(), None);
}

#[test]
fn nothing_is_underneath_the_last_new_card_of_the_day() {
    let mut col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("A", None, at(MORNING)).unwrap();
    for i in 0..21 {
        col.add_card(&deck, &Side::text(format!("a{i}")), &Side::text("x"), at(MORNING)).unwrap();
    }
    for _ in 0..19 {
        let card = col.next_card(None, at(MORNING)).unwrap().unwrap();
        col.answer(&card.id, Answer::Knew, at(MORNING)).unwrap();
    }

    let last = col.next_card(None, at(MORNING)).unwrap().unwrap();
    assert_eq!(col.next_card_after(None, &last.id, at(MORNING)).unwrap(), None);
    col.answer(&last.id, Answer::Knew, at(MORNING)).unwrap();
    assert_eq!(col.next_card(None, at(MORNING)).unwrap(), None);
}

#[test]
fn studying_a_deck_includes_its_sub_decks_only() {
    let mut col = Collection::open_in_memory().unwrap();
    let lang = col.create_deck("Languages", None, at(MORNING)).unwrap();
    let de = col.create_deck("German", Some(&lang), at(MORNING)).unwrap();
    let other = col.create_deck("Other", None, at(MORNING)).unwrap();
    let nested = col.add_card(&de, &Side::text("die Katze"), &Side::text("the cat"), at(MORNING)).unwrap();
    col.add_card(&other, &Side::text("elsewhere"), &Side::text("x"), at(MORNING)).unwrap();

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
    let card = col.add_card(&deck, &Side::text("Q"), &Side::text("A"), at(MORNING)).unwrap();
    col.answer(&card, Answer::Knew, at(MORNING)).unwrap();

    assert_eq!(col.undo_last_review(at(MORNING + 10 * MINUTE)).unwrap(), Some(card.clone()));
    assert_eq!(col.study_counts(None, at(MORNING)).unwrap(), StudyCounts { due: 0, new: 1 });
    assert_eq!(col.next_card(None, at(MORNING)).unwrap().unwrap().id, card);
    assert_eq!(col.undo_last_review(at(MORNING + 10 * MINUTE)).unwrap(), None);
}

#[test]
fn undo_restores_the_previous_schedule() {
    let mut col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("D", None, at(MORNING)).unwrap();
    let card = col.add_card(&deck, &Side::text("Q"), &Side::text("A"), at(MORNING)).unwrap();
    col.answer(&card, Answer::Forgot, at(MORNING)).unwrap();
    col.answer(&card, Answer::Knew, at(MORNING + 5 * MINUTE)).unwrap();
    assert_eq!(col.next_card(None, at(MORNING + 6 * MINUTE)).unwrap(), None);

    col.undo_last_review(at(MORNING + 10 * MINUTE)).unwrap();
    assert_eq!(col.next_card(None, at(MORNING + 6 * MINUTE)).unwrap().unwrap().id, card);
}

#[test]
fn deleted_cards_are_never_shown() {
    let col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("D", None, at(MORNING)).unwrap();
    let card = col.add_card(&deck, &Side::text("Q"), &Side::text("A"), at(MORNING)).unwrap();
    col.delete_card(&card, at(MORNING)).unwrap();

    assert_eq!(col.next_card(None, at(MORNING)).unwrap(), None);
    assert!(matches!(col.card(&card), Err(Error::NotFound)));
    assert!(col.cards_in_deck(&deck).unwrap().is_empty());
}

#[test]
fn editing_keeps_the_card_and_rejects_empty_fronts() {
    let col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("D", None, at(MORNING)).unwrap();
    let card = col.add_card(&deck, &Side::text("  Q  "), &Side::text(" A "), at(MORNING)).unwrap();
    assert_eq!(col.card(&card).unwrap().front.text, "Q");

    col.update_card(&card, &Side::text("Q2"), &Side::text("A2"), at(MORNING)).unwrap();
    assert_eq!(col.card(&card).unwrap().back.text, "A2");
    assert!(matches!(col.add_card(&deck, &Side::text("   "), &Side::text("x"), at(MORNING)), Err(Error::Empty("front"))));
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
        let card = col.add_card(&deck, &Side::text("Q"), &Side::text("A"), at(MORNING)).unwrap();
        col.answer(&card, Answer::Forgot, at(MORNING)).unwrap();
    }
    let col = Collection::open(&path).unwrap();
    assert_eq!(col.decks().unwrap().len(), 1);
    assert_eq!(col.study_counts(None, at(MORNING)).unwrap(), StudyCounts { due: 1, new: 0 });
    std::fs::remove_dir_all(&dir).unwrap();
}

#[test]
fn a_moved_deck_takes_its_cards_and_never_goes_into_itself() {
    let col = Collection::open_in_memory().unwrap();
    let languages = col.create_deck("Languages", None, at(MORNING)).unwrap();
    let german = col.create_deck("German", None, at(MORNING)).unwrap();
    let sayings = col.create_deck("Sayings", Some(&german), at(MORNING)).unwrap();
    col.add_card(&sayings, &Side::text("Das ist mir Wurst."), &Side::text("I don't care."), at(MORNING)).unwrap();

    col.move_deck(&german, Some(&languages), at(MORNING)).unwrap();
    assert_eq!(col.card_count(Some(&languages)).unwrap(), 1);
    let moved = col.decks().unwrap().into_iter().find(|d| d.id == german).unwrap();
    assert_eq!(moved.parent, Some(languages.clone()));

    assert!(matches!(col.move_deck(&german, Some(&german), at(MORNING)), Err(Error::DeckIntoItself)));
    assert!(matches!(col.move_deck(&languages, Some(&sayings), at(MORNING)), Err(Error::DeckIntoItself)));

    col.move_deck(&german, None, at(MORNING)).unwrap();
    assert_eq!(col.card_count(Some(&languages)).unwrap(), 0);
    assert_eq!(col.card_count(Some(&german)).unwrap(), 1);
}

#[test]
fn a_deleted_card_can_be_restored_while_its_deck_exists() {
    let mut col = Collection::open_in_memory().unwrap();
    let german = col.create_deck("German", None, at(MORNING)).unwrap();
    let english = col.create_deck("English", None, at(MORNING)).unwrap();
    let kept = col.add_card(&german, &Side::text("die Ausrede"), &Side::text("the excuse"), at(MORNING)).unwrap();
    let lost = col.add_card(&english, &Side::text("a piece of cake"), &Side::text("ein Kinderspiel"), at(MORNING)).unwrap();

    col.delete_card(&kept, at(MORNING + MINUTE)).unwrap();
    col.delete_card(&lost, at(MORNING + 2 * MINUTE)).unwrap();
    assert_eq!(col.deleted_cards(MORNING).unwrap().len(), 2);
    assert_eq!(col.deleted_cards(MORNING + 2 * MINUTE).unwrap().len(), 1, "older deletions fall out");

    col.delete_deck(&english, at(MORNING + 3 * MINUTE)).unwrap();
    let listed: Vec<_> = col.deleted_cards(MORNING).unwrap().into_iter().map(|c| c.id).collect();
    assert_eq!(listed, vec![kept.clone()], "a card whose deck is gone is not offered");
    assert!(matches!(col.restore_card(&lost, at(MORNING + 4 * MINUTE)), Err(Error::NotFound)));

    col.restore_card(&kept, at(MORNING + 4 * MINUTE)).unwrap();
    assert_eq!(col.card(&kept).unwrap().front.text, "die Ausrede");
    assert!(col.deleted_cards(MORNING).unwrap().is_empty());
}

#[test]
fn deleting_a_deck_removes_sub_decks_and_cards() {
    let mut col = Collection::open_in_memory().unwrap();
    let lang = col.create_deck("Languages", None, at(MORNING)).unwrap();
    let de = col.create_deck("German", Some(&lang), at(MORNING)).unwrap();
    let keep = col.create_deck("Keep", None, at(MORNING)).unwrap();
    col.add_card(&de, &Side::text("die Katze"), &Side::text("the cat"), at(MORNING)).unwrap();
    col.add_card(&keep, &Side::text("Q"), &Side::text("A"), at(MORNING)).unwrap();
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

    let card = col.add_card(&deck, &Side::text("Q"), &Side::text("A"), at(MORNING)).unwrap();
    col.answer(&card, Answer::Forgot, at(MORNING)).unwrap();
    col.answer(&card, Answer::Knew, at(MORNING + MINUTE)).unwrap();
    assert_eq!(col.reviewed_today(at(MORNING + MINUTE)).unwrap(), 2);
    assert_eq!(col.reviewed_today(at(MORNING + DAY)).unwrap(), 0);
}

#[test]
fn a_draft_is_kept_but_never_studied_until_it_has_a_back() {
    let col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("German", None, at(MORNING)).unwrap();
    let draft = col.add_card(&deck, &Side::text("das Fernweh"), &Side::default(), at(MORNING)).unwrap();

    assert!(col.card(&draft).unwrap().is_draft());
    assert_eq!((col.card_count(None).unwrap(), col.draft_count(None).unwrap()), (1, 1));
    assert_eq!(col.study_counts(None, at(MORNING)).unwrap().total(), 0);
    assert_eq!(col.next_card(None, at(MORNING)).unwrap(), None);

    let front = Side::text("das Fernweh");
    col.update_card(&draft, &front, &Side::text("longing for faraway places"), at(MORNING)).unwrap();
    assert_eq!(col.draft_count(None).unwrap(), 0);
    assert_eq!(col.next_card(None, at(MORNING)).unwrap().unwrap().id, draft);
}

#[test]
fn a_picture_alone_is_a_valid_front_and_unknown_media_are_refused() {
    let col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("D", None, at(MORNING)).unwrap();
    let picture = col.add_media(PIXEL_PNG, at(MORNING)).unwrap();
    assert_eq!(col.add_media(PIXEL_PNG, at(MORNING)).unwrap(), picture);

    let front = Side::with_media(String::new(), vec![picture.clone()]);
    let card = col.add_card(&deck, &front, &Side::text("a pixel"), at(MORNING)).unwrap();
    assert_eq!(col.card(&card).unwrap().front.media, vec![picture.clone()]);
    let media = col.media(&picture).unwrap();
    assert_eq!((media.mime.as_str(), media.width, media.height), ("image/png", Some(1), Some(1)));

    let unknown = Side::with_media("Q", vec![MediaId::of(b"never added")]);
    assert!(matches!(col.add_card(&deck, &unknown, &Side::default(), at(MORNING)), Err(Error::UnknownMedia(_))));
    assert!(matches!(col.add_media(b"%PDF-1.7", at(MORNING)), Err(Error::UnsupportedMedia)));
}

#[test]
fn a_picture_keeps_the_width_it_was_given_until_it_leaves_the_side() {
    let col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("D", None, at(MORNING)).unwrap();
    let picture = col.add_media(PIXEL_PNG, at(MORNING)).unwrap();
    let mut back = Side::with_media("die Brücke", vec![picture.clone()]);
    back.widths.insert(picture.clone(), 120);
    let card = col.add_card(&deck, &Side::text("the bridge"), &back, at(MORNING)).unwrap();
    assert_eq!(col.card(&card).unwrap().back.widths.get(&picture), Some(&120));

    back.media.clear();
    col.update_card(&card, &Side::text("the bridge"), &back, at(MORNING)).unwrap();
    assert!(col.card(&card).unwrap().back.widths.is_empty());

    let mut tiny = Side::with_media("die Brücke", vec![picture.clone()]);
    tiny.widths.insert(picture, 10);
    assert!(matches!(col.update_card(&card, &Side::text("the bridge"), &tiny, at(MORNING)), Err(Error::PictureWidth(10))));
}

#[test]
fn a_picture_keeps_its_place_row_and_border_until_it_leaves_the_side() {
    let col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("D", None, at(MORNING)).unwrap();
    let picture = col.add_media(PIXEL_PNG, at(MORNING)).unwrap();
    let other = col.add_media(&[PIXEL_PNG, b" "].concat(), at(MORNING)).unwrap();
    let back = Side::from_parts(&[
        Part::Picture { id: picture.clone(), width: None, beside: false, border: Some(PictureBorder::Shadow) },
        Part::Picture { id: other.clone(), width: None, beside: true, border: None },
        Part::Text("die Brücke".into()),
    ]);
    let card = col.add_card(&deck, &Side::text("the bridge"), &back, at(MORNING)).unwrap();
    assert_eq!(col.card(&card).unwrap().back.parts(), back.parts());

    let mut without = back.clone();
    without.media.clear();
    col.update_card(&card, &Side::text("the bridge"), &without, at(MORNING)).unwrap();
    assert!(col.card(&card).unwrap().back.places.is_empty());
    assert!(col.card(&card).unwrap().back.beside.is_empty());
    assert!(col.card(&card).unwrap().back.borders.is_empty());
}

#[test]
fn media_files_are_stored_beside_the_collection() {
    let dir = tempfile::tempdir().unwrap();
    let col = Collection::open(&dir.path().join("collection.sqlite")).unwrap();
    let picture = col.add_media(PIXEL_PNG, at(MORNING)).unwrap();
    let path = col.media_path(&picture).unwrap();
    assert_eq!(path, dir.path().join("media").join(picture.as_str()));
    assert_eq!(std::fs::read(path).unwrap(), PIXEL_PNG);
}

#[test]
fn changing_a_grade_reschedules_as_if_given_at_the_original_time() {
    let mut col = Collection::open_in_memory().unwrap();
    let deck = col.create_deck("D", None, at(MORNING)).unwrap();
    let card = col.add_card(&deck, &Side::text("Q"), &Side::text("A"), at(MORNING)).unwrap();
    let slot = col.answer(&card, Answer::Knew, at(MORNING)).unwrap();
    assert_eq!(col.next_card(None, at(MORNING + MINUTE)).unwrap(), None);

    // Swiped wrong: it was forgotten after all, so it comes back within the session.
    col.regrade(&slot, Some(Answer::Forgot), at(MORNING + MINUTE)).unwrap();
    assert_eq!(col.review_slot(&slot).unwrap().answer, Some(Answer::Forgot));
    assert_eq!(col.next_card(None, at(MORNING + 15 * MINUTE)).unwrap().unwrap().id, card);
    assert_eq!(col.reviewed_today(at(MORNING + MINUTE)).unwrap(), 1);

    col.regrade(&slot, None, at(MORNING + 2 * MINUTE)).unwrap();
    assert_eq!(col.review_slot(&slot).unwrap().answer, None);
    assert_eq!(col.study_counts(None, at(MORNING)).unwrap(), StudyCounts { due: 0, new: 1 });

    col.regrade(&slot, Some(Answer::Knew), at(MORNING + 3 * MINUTE)).unwrap();
    assert_eq!(col.next_card(None, at(MORNING + 4 * MINUTE)).unwrap(), None);
}

/// One transparent pixel.
const PIXEL_PNG: &[u8] = &[
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
];
