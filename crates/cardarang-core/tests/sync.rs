use cardarang_core::{
    Answer, Card, ChangeSet, Collection, MediaId, Now, PictureBorder, Pull, Result, Side, StudyCounts, SyncServer,
};

const CET: i32 = 3600;
const MINUTE: i64 = 60_000;
const DAY: i64 = 86_400_000;
/// 2026-11-23 08:00 CET.
const MORNING: i64 = 1_795_417_200_000;

fn at(ms: i64) -> Now {
    Now::new(ms, CET)
}

/// The server is the same `Collection`, reached in-process instead of HTTP.
struct Server(Collection);

impl SyncServer for Server {
    fn pull(&mut self, since_usn: i64) -> Result<Pull> {
        self.0.changes_since(since_usn)
    }

    fn push(&mut self, changes: ChangeSet) -> Result<()> {
        self.0.accept_push(&changes).map(|_| ())
    }

    fn missing_media(&mut self, ids: &[MediaId]) -> Result<Vec<MediaId>> {
        Ok(self.0.missing_media_files(ids))
    }

    fn upload_media(&mut self, id: &MediaId, bytes: &[u8]) -> Result<()> {
        self.0.store_media_file(id, bytes)
    }

    fn download_media(&mut self, id: &MediaId) -> Result<Vec<u8>> {
        self.0.media_bytes(id)
    }
}

/// One transparent pixel.
const PIXEL_PNG: &[u8] = &[
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01, 0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0D, 0x49, 0x44, 0x41, 0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00, 0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
];

fn setup() -> (Server, Collection, Collection) {
    (
        Server(Collection::open_in_memory().unwrap()),
        Collection::open_in_memory().unwrap(),
        Collection::open_in_memory().unwrap(),
    )
}

fn all_cards(col: &Collection) -> Vec<Card> {
    let mut cards: Vec<Card> = col
        .decks()
        .unwrap()
        .iter()
        .flat_map(|d| col.cards_in_deck(&d.id).unwrap())
        .collect();
    cards.sort_by(|a, b| a.id.0.cmp(&b.id.0));
    cards
}

/// Two devices have converged when they hold the same cards and would
/// schedule them identically over the coming months.
fn assert_converged(a: &Collection, b: &Collection) {
    assert_eq!(all_cards(a), all_cards(b));
    for day in 0..90 {
        let now = at(MORNING + day * DAY);
        assert_eq!(a.study_counts(None, now).unwrap(), b.study_counts(None, now).unwrap(), "day {day}");
    }
}

#[test]
fn card_added_on_laptop_appears_on_phone() {
    let (mut server, mut laptop, mut phone) = setup();
    let deck = laptop.create_deck("German", None, at(MORNING)).unwrap();
    laptop.add_card(&deck, &Side::text("die Katze"), &Side::text("the cat"), at(MORNING)).unwrap();

    assert_eq!(laptop.sync(&mut server).unwrap().pushed, 2);
    phone.sync(&mut server).unwrap();

    assert_eq!(phone.next_card(None, at(MORNING)).unwrap().unwrap().front.text, "die Katze");
    assert_converged(&laptop, &phone);
}

#[test]
fn offline_reviews_on_two_devices_both_count() {
    let (mut server, mut laptop, mut phone) = setup();
    let deck = laptop.create_deck("D", None, at(MORNING)).unwrap();
    let card = laptop.add_card(&deck, &Side::text("Q"), &Side::text("A"), at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    // Both offline: phone fails the card in the morning, laptop knows it at night.
    phone.answer(&card, Answer::Forgot, at(MORNING)).unwrap();
    phone.answer(&card, Answer::Knew, at(MORNING + 5 * MINUTE)).unwrap();
    laptop.answer(&card, Answer::Knew, at(MORNING + 12 * 60 * MINUTE)).unwrap();

    phone.sync(&mut server).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    assert_converged(&laptop, &phone);
    assert_converged(&laptop, &server.0);
}

#[test]
fn later_edit_wins_everywhere() {
    let (mut server, mut laptop, mut phone) = setup();
    let deck = laptop.create_deck("D", None, at(MORNING)).unwrap();
    let card = laptop.add_card(&deck, &Side::text("Q"), &Side::text("old"), at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    phone.update_card(&card, &Side::text("Q"), &Side::text("phone"), at(MORNING + 2 * MINUTE)).unwrap();
    laptop.update_card(&card, &Side::text("Q"), &Side::text("laptop"), at(MORNING + MINUTE)).unwrap();
    // The laptop syncs last, but its edit is older and must not win.
    phone.sync(&mut server).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    assert_eq!(laptop.card(&card).unwrap().back.text, "phone");
    assert_converged(&laptop, &phone);
}

#[test]
fn simultaneous_edits_converge() {
    let (mut server, mut laptop, mut phone) = setup();
    let deck = laptop.create_deck("D", None, at(MORNING)).unwrap();
    let card = laptop.add_card(&deck, &Side::text("Q"), &Side::text("old"), at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    let same_instant = at(MORNING + MINUTE);
    laptop.update_card(&card, &Side::text("Q"), &Side::text("laptop"), same_instant).unwrap();
    phone.update_card(&card, &Side::text("Q"), &Side::text("phone"), same_instant).unwrap();
    for _ in 0..2 {
        laptop.sync(&mut server).unwrap();
        phone.sync(&mut server).unwrap();
    }

    assert_converged(&laptop, &phone);
}

#[test]
fn deletion_propagates() {
    let (mut server, mut laptop, mut phone) = setup();
    let deck = laptop.create_deck("D", None, at(MORNING)).unwrap();
    let card = laptop.add_card(&deck, &Side::text("Q"), &Side::text("A"), at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    phone.delete_card(&card, at(MORNING + MINUTE)).unwrap();
    phone.sync(&mut server).unwrap();
    laptop.sync(&mut server).unwrap();

    assert_eq!(laptop.next_card(None, at(MORNING)).unwrap(), None);
    assert_converged(&laptop, &phone);
}

#[test]
fn a_moved_deck_arrives_moved() {
    let (mut server, mut laptop, mut phone) = setup();
    let english = laptop.create_deck("English", None, at(MORNING)).unwrap();
    let idioms = laptop.create_deck("Idioms", None, at(MORNING)).unwrap();
    laptop.add_card(&idioms, &Side::text("a piece of cake"), &Side::text("ein Kinderspiel"), at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    laptop.move_deck(&idioms, Some(&english), at(MORNING + 1000)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    assert_eq!(phone.card_count(Some(&english)).unwrap(), 1);
}

#[test]
fn a_deck_style_reaches_every_device() {
    let (mut server, mut laptop, mut phone) = setup();
    let german = laptop.create_deck("German", None, at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    phone.set_deck_style(&german, "orange", "🇩🇪", at(MORNING + 1000)).unwrap();
    phone.sync(&mut server).unwrap();
    laptop.sync(&mut server).unwrap();

    let deck = &laptop.decks().unwrap()[0];
    assert_eq!((deck.color.as_str(), deck.symbol.as_str()), ("orange", "🇩🇪"));
    assert_eq!(laptop.decks().unwrap(), phone.decks().unwrap());
}

#[test]
fn a_restored_card_comes_back_on_every_device() {
    let (mut server, mut laptop, mut phone) = setup();
    let deck = laptop.create_deck("German", None, at(MORNING)).unwrap();
    let card = laptop.add_card(&deck, &Side::text("die Ausrede"), &Side::text("the excuse"), at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    phone.delete_card(&card, at(MORNING + 1000)).unwrap();
    phone.sync(&mut server).unwrap();
    laptop.sync(&mut server).unwrap();
    assert_eq!(laptop.card_count(None).unwrap(), 0);

    laptop.restore_card(&card, at(MORNING + 2000)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();
    assert_eq!(phone.card_count(None).unwrap(), 1);
}

#[test]
fn nested_decks_sync_in_any_order() {
    let (mut server, mut laptop, mut phone) = setup();
    let parent = laptop.create_deck("Languages", None, at(MORNING)).unwrap();
    let child = laptop.create_deck("German", Some(&parent), at(MORNING)).unwrap();
    laptop.add_card(&child, &Side::text("die Katze"), &Side::text("the cat"), at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    assert_eq!(phone.study_counts(Some(&parent), at(MORNING)).unwrap(), StudyCounts { due: 0, new: 1 });
}

#[test]
fn nothing_is_pushed_twice() {
    let (mut server, mut laptop, _) = setup();
    let deck = laptop.create_deck("D", None, at(MORNING)).unwrap();
    laptop.add_card(&deck, &Side::text("Q"), &Side::text("A"), at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();

    assert_eq!(laptop.sync(&mut server).unwrap().pushed, 0);
    assert!(laptop.pending_changes().unwrap().is_empty());
}

#[test]
fn an_undo_after_a_sync_reaches_every_device() {
    let (mut server, mut laptop, mut phone) = setup();
    let deck = laptop.create_deck("D", None, at(MORNING)).unwrap();
    let card = laptop.add_card(&deck, &Side::text("Q"), &Side::text("A"), at(MORNING)).unwrap();
    laptop.answer(&card, Answer::Knew, at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();
    assert_eq!(phone.study_counts(None, at(MORNING)).unwrap().total(), 0);

    assert_eq!(laptop.undo_last_review(at(MORNING + MINUTE)).unwrap(), Some(card));
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();
    assert_eq!(phone.study_counts(None, at(MORNING)).unwrap(), StudyCounts { due: 0, new: 1 });
    assert_converged(&laptop, &phone);
}

#[test]
fn a_grade_changed_on_two_devices_settles_on_the_later_change() {
    let (mut server, mut laptop, mut phone) = setup();
    let deck = laptop.create_deck("D", None, at(MORNING)).unwrap();
    let card = laptop.add_card(&deck, &Side::text("Q"), &Side::text("A"), at(MORNING)).unwrap();
    let slot = laptop.answer(&card, Answer::Knew, at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    // Offline, both change the same answer; the phone does it later.
    laptop.regrade(&slot, Some(Answer::Forgot), at(MORNING + MINUTE)).unwrap();
    phone.regrade(&slot, Some(Answer::Knew), at(MORNING + 2 * MINUTE)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();
    laptop.sync(&mut server).unwrap();

    assert_eq!(laptop.review_slot(&slot).unwrap().answer, Some(Answer::Knew));
    assert_converged(&laptop, &phone);
}

#[test]
fn a_picture_travels_with_its_card() {
    let (mut server, mut laptop, mut phone) = setup();
    let deck = laptop.create_deck("D", None, at(MORNING)).unwrap();
    let picture = laptop.add_media(PIXEL_PNG, at(MORNING)).unwrap();
    let front = Side::with_media(String::new(), vec![picture.clone()]);
    laptop.add_card(&deck, &front, &Side::text("a pixel"), at(MORNING)).unwrap();

    let sent = laptop.sync(&mut server).unwrap();
    assert_eq!((sent.files_uploaded, sent.pushed), (1, 3));
    let received = phone.sync(&mut server).unwrap();
    assert_eq!((received.files_downloaded, received.files_missing), (1, 0));

    assert_eq!(phone.media_bytes(&picture).unwrap(), PIXEL_PNG);
    assert_eq!(phone.next_card(None, at(MORNING)).unwrap().unwrap().front.media, vec![picture]);
    assert_eq!(laptop.sync(&mut server).unwrap().files_uploaded, 0);
    assert_converged(&laptop, &phone);
}

#[test]
fn a_picture_width_reaches_every_device() {
    let (mut server, mut laptop, mut phone) = setup();
    let deck = laptop.create_deck("D", None, at(MORNING)).unwrap();
    let picture = laptop.add_media(PIXEL_PNG, at(MORNING)).unwrap();
    let mut front = Side::with_media("die Brücke", vec![picture.clone()]);
    let card = laptop.add_card(&deck, &front, &Side::text("the bridge"), at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    front.widths.insert(picture.clone(), 160);
    phone.update_card(&card, &front, &Side::text("the bridge"), at(MORNING + 1000)).unwrap();
    phone.sync(&mut server).unwrap();
    laptop.sync(&mut server).unwrap();

    assert_eq!(laptop.card(&card).unwrap().front.widths.get(&picture), Some(&160));
    assert_converged(&laptop, &phone);
}

#[test]
fn a_picture_place_reaches_every_device() {
    let (mut server, mut laptop, mut phone) = setup();
    let deck = laptop.create_deck("D", None, at(MORNING)).unwrap();
    let picture = laptop.add_media(PIXEL_PNG, at(MORNING)).unwrap();
    let mut front = Side::with_media("die Brücke\n\nthe bridge", vec![picture.clone()]);
    let card = laptop.add_card(&deck, &front, &Side::text("over the river"), at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    front.places.insert(picture.clone(), 1);
    phone.update_card(&card, &front, &Side::text("over the river"), at(MORNING + 1000)).unwrap();
    phone.sync(&mut server).unwrap();
    laptop.sync(&mut server).unwrap();

    assert_eq!(laptop.card(&card).unwrap().front.places.get(&picture), Some(&1));
    assert_converged(&laptop, &phone);
}

#[test]
fn a_row_of_pictures_reaches_every_device() {
    let (mut server, mut laptop, mut phone) = setup();
    let deck = laptop.create_deck("D", None, at(MORNING)).unwrap();
    let left = laptop.add_media(PIXEL_PNG, at(MORNING)).unwrap();
    let right = laptop.add_media(&[PIXEL_PNG, b" "].concat(), at(MORNING)).unwrap();
    let mut back = Side::with_media("the bridge", vec![left.clone(), right.clone()]);
    let card = laptop.add_card(&deck, &Side::text("die Brücke"), &back, at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    back.beside.insert(right.clone());
    phone.update_card(&card, &Side::text("die Brücke"), &back, at(MORNING + 1000)).unwrap();
    phone.sync(&mut server).unwrap();
    laptop.sync(&mut server).unwrap();

    assert!(laptop.card(&card).unwrap().back.beside.contains(&right));
    assert_converged(&laptop, &phone);
}

#[test]
fn a_picture_border_reaches_every_device() {
    let (mut server, mut laptop, mut phone) = setup();
    let deck = laptop.create_deck("D", None, at(MORNING)).unwrap();
    let picture = laptop.add_media(PIXEL_PNG, at(MORNING)).unwrap();
    let mut back = Side::with_media("the bridge", vec![picture.clone()]);
    back.borders.insert(picture.clone(), PictureBorder::Shadow);
    let card = laptop.add_card(&deck, &Side::text("die Brücke"), &back, at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();
    assert_eq!(phone.card(&card).unwrap().back.borders.get(&picture), Some(&PictureBorder::Shadow));

    back.borders.insert(picture.clone(), PictureBorder::Frame);
    phone.update_card(&card, &Side::text("die Brücke"), &back, at(MORNING + 1000)).unwrap();
    phone.sync(&mut server).unwrap();
    laptop.sync(&mut server).unwrap();

    assert_eq!(laptop.card(&card).unwrap().back.borders.get(&picture), Some(&PictureBorder::Frame));
    assert_converged(&laptop, &phone);
}

#[test]
fn a_file_that_does_not_match_its_id_is_refused() {
    let (server, _, _) = setup();
    let id = MediaId::of(b"something else");
    assert!(server.0.store_media_file(&id, PIXEL_PNG).is_err());
}

#[test]
fn cards_created_on_the_server_reach_clients() {
    // How cards added through MCP will arrive on devices.
    let (mut server, mut laptop, _) = setup();
    let deck = server.0.create_deck("From Claude", None, at(MORNING)).unwrap();
    server.0.add_card(&deck, &Side::text("Q"), &Side::text("A"), at(MORNING)).unwrap();

    laptop.sync(&mut server).unwrap();
    assert_eq!(laptop.next_card(None, at(MORNING)).unwrap().unwrap().front.text, "Q");
}
