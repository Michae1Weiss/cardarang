//! The API as Swift sees it: values and errors survive the conversion. The study rules
//! themselves are tested in cardarang-core.

use std::sync::Arc;

use cardarang_ffi::{
    Answer, Block, CardCollection, CardarangError, ListMarker, MediaKind, Now, Side, SidePart, move_picture, side_from_parts,
    side_parts,
};

const MORNING: Now = Now { ms: 1_767_254_400_000, utc_offset_secs: 3600 };

fn later(minutes: i64) -> Now {
    Now { ms: MORNING.ms + minutes * 60_000, ..MORNING }
}

fn text(text: &str) -> Side {
    Side { text: text.to_owned(), media: Vec::new(), ..Default::default() }
}

#[test]
fn a_card_with_a_picture_is_studied_regraded_and_undone() {
    let dir = tempfile::tempdir().unwrap();
    let path = dir.path().join("collection.sqlite");
    let col = CardCollection::open(path.to_string_lossy().into_owned()).unwrap();
    let deck = col.create_deck("Birds".into(), None, MORNING).unwrap();

    let picture = col.add_media(PIXEL_PNG.to_vec(), MORNING).unwrap();
    let front = Side { text: String::new(), media: vec![picture.clone()], ..Default::default() };
    let card = col.add_card(deck.clone(), front.clone(), text("a **robin**"), MORNING).unwrap();

    let next = col.next_card(Some(deck.clone()), MORNING).unwrap().unwrap();
    assert_eq!((next.id.as_str(), &next.front, next.is_draft), (card.as_str(), &front, false));
    let media = col.media(picture.clone()).unwrap();
    assert_eq!((media.kind, media.width, media.height), (MediaKind::Image, Some(1), Some(1)));
    let file = col.media_path(picture.clone()).unwrap().unwrap();
    assert_eq!(std::fs::read(file).unwrap(), PIXEL_PNG);

    let slot = col.answer(card.clone(), Answer::Knew, later(1)).unwrap();
    assert_eq!(col.study_counts(Some(deck.clone()), later(1)).unwrap().new, 0);
    col.regrade(slot.clone(), Some(Answer::Forgot), later(2)).unwrap();
    assert_eq!(col.review_slot(slot.clone()).unwrap().answer, Some(Answer::Forgot));

    assert_eq!(col.undo_last_review(later(3)).unwrap(), Some(card));
    assert_eq!(col.review_slot(slot).unwrap().answer, None);
    assert_eq!(col.study_counts(Some(deck), later(3)).unwrap().new, 1);
}

#[test]
fn a_card_without_a_back_is_a_draft() {
    let col = CardCollection::open_in_memory().unwrap();
    let deck = col.create_deck("D".into(), None, MORNING).unwrap();
    let card = col.add_card(deck.clone(), text("das Fernweh"), Side::default(), MORNING).unwrap();

    assert!(col.card(card).unwrap().is_draft);
    assert_eq!(col.draft_count(Some(deck.clone())).unwrap(), 1);
    assert_eq!(col.next_card(Some(deck), MORNING).unwrap(), None);
}

#[test]
fn the_card_underneath_is_the_next_one_in_the_scope() {
    let col = CardCollection::open_in_memory().unwrap();
    let deck = col.create_deck("D".into(), None, MORNING).unwrap();
    let first = col.add_card(deck.clone(), text("eins"), text("one"), MORNING).unwrap();
    let second = col.add_card(deck.clone(), text("zwei"), text("two"), MORNING).unwrap();

    let underneath = col.next_card_after(Some(deck.clone()), first.clone(), MORNING).unwrap().unwrap();
    assert_eq!(underneath.id, second);
    assert_eq!(col.next_card_after(Some(deck), second, MORNING).unwrap().map(|c| c.id), Some(first));
}

#[test]
fn a_deck_moves_under_another_but_not_into_itself() {
    let col = CardCollection::open_in_memory().unwrap();
    let parent = col.create_deck("English".into(), None, MORNING).unwrap();
    let child = col.create_deck("Idioms".into(), None, MORNING).unwrap();

    col.move_deck(child.clone(), Some(parent.clone()), MORNING).unwrap();
    let decks = col.decks().unwrap();
    assert_eq!(decks.iter().find(|d| d.id == child).unwrap().parent, Some(parent.clone()));
    assert!(matches!(col.move_deck(parent, Some(child), MORNING), Err(CardarangError::DeckIntoItself)));
}

#[test]
fn a_deleted_card_is_listed_and_restored() {
    let col = CardCollection::open_in_memory().unwrap();
    let deck = col.create_deck("German".into(), None, MORNING).unwrap();
    let card = col.add_card(deck, text("die Ausrede"), text("the excuse"), MORNING).unwrap();

    col.delete_card(card.clone(), later(1)).unwrap();
    assert_eq!(col.deleted_cards(MORNING.ms).unwrap().iter().map(|c| c.id.clone()).collect::<Vec<_>>(), vec![card.clone()]);
    col.restore_card(card.clone(), later(2)).unwrap();
    assert_eq!(col.card(card).unwrap().front, text("die Ausrede"));
}

#[test]
fn errors_keep_their_kind() {
    let col = CardCollection::open_in_memory().unwrap();
    let deck = col.create_deck("D".into(), None, MORNING).unwrap();

    let bad_media = Side { text: "x".into(), media: vec!["../../etc/passwd".into()], ..Default::default() };
    assert!(matches!(
        col.add_card(deck.clone(), bad_media, text("y"), MORNING),
        Err(CardarangError::InvalidMediaId { .. })
    ));
    assert!(matches!(col.card("no such card".into()), Err(CardarangError::NotFound)));
    assert!(matches!(col.create_deck(" ".into(), None, MORNING), Err(CardarangError::Empty { .. })));
    assert!(matches!(col.add_media(b"plain text".to_vec(), MORNING), Err(CardarangError::UnsupportedMedia)));
}

#[test]
fn markdown_arrives_as_blocks_of_styled_spans() {
    let blocks = cardarang_ffi::parse_markdown("the **squirrels**\n\n1. one".into());

    let [Block::Paragraph { spans }, Block::ListItem { marker, depth: 0, .. }] = blocks.as_slice() else {
        panic!("unexpected blocks: {blocks:?}");
    };
    assert_eq!(spans[1].text, "squirrels");
    assert!(spans[1].style.bold && !spans[0].style.bold);
    assert_eq!(*marker, ListMarker::Number { value: 1 });
}

#[test]
fn one_collection_serves_several_threads() {
    let col = CardCollection::open_in_memory().unwrap();
    let deck = col.create_deck("D".into(), None, MORNING).unwrap();

    let threads: Vec<_> = (0..4)
        .map(|i| {
            let (col, deck) = (Arc::clone(&col), deck.clone());
            std::thread::spawn(move || col.add_card(deck, text(&format!("card {i}")), text("back"), MORNING))
        })
        .collect();
    for thread in threads {
        thread.join().unwrap().unwrap();
    }
    assert_eq!(col.card_count(Some(deck)).unwrap(), 4);
}

#[test]
fn a_picture_put_between_two_texts_stays_there() {
    let picture = "b3".repeat(32);
    let parts = vec![
        SidePart::Text { text: "der Hund".into() },
        SidePart::Picture { id: picture.clone(), width: Some(120) },
        SidePart::Text { text: "the dog".into() },
    ];
    let side = side_from_parts(parts.clone()).unwrap();
    assert_eq!(side.text, "der Hund\n\nthe dog");
    assert_eq!(side_parts(side.clone()).unwrap(), parts);

    let moved = move_picture(side, picture.clone(), false).unwrap().unwrap();
    assert_eq!(side_parts(moved.clone()).unwrap().last(), Some(&SidePart::Picture { id: picture.clone(), width: Some(120) }));
    assert_eq!(move_picture(moved, picture, false).unwrap(), None);
}

/// A valid 1x1 PNG.
const PIXEL_PNG: &[u8] = &[
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
];
