use cardarang_core::{
    Answer, Card, ChangeSet, Collection, Now, Pull, Result, StudyCounts, SyncServer,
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
}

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
    let deck = laptop.create_deck("Japanese", None, at(MORNING)).unwrap();
    laptop.add_card(&deck, "猫", "cat", at(MORNING)).unwrap();

    assert_eq!(laptop.sync(&mut server).unwrap().pushed, 2);
    phone.sync(&mut server).unwrap();

    assert_eq!(phone.next_card(None, at(MORNING)).unwrap().unwrap().front, "猫");
    assert_converged(&laptop, &phone);
}

#[test]
fn offline_reviews_on_two_devices_both_count() {
    let (mut server, mut laptop, mut phone) = setup();
    let deck = laptop.create_deck("D", None, at(MORNING)).unwrap();
    let card = laptop.add_card(&deck, "Q", "A", at(MORNING)).unwrap();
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
    let card = laptop.add_card(&deck, "Q", "old", at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    phone.update_card(&card, "Q", "phone", at(MORNING + 2 * MINUTE)).unwrap();
    laptop.update_card(&card, "Q", "laptop", at(MORNING + MINUTE)).unwrap();
    // The laptop syncs last, but its edit is older and must not win.
    phone.sync(&mut server).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    assert_eq!(laptop.card(&card).unwrap().back, "phone");
    assert_converged(&laptop, &phone);
}

#[test]
fn simultaneous_edits_converge() {
    let (mut server, mut laptop, mut phone) = setup();
    let deck = laptop.create_deck("D", None, at(MORNING)).unwrap();
    let card = laptop.add_card(&deck, "Q", "old", at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    let same_instant = at(MORNING + MINUTE);
    laptop.update_card(&card, "Q", "laptop", same_instant).unwrap();
    phone.update_card(&card, "Q", "phone", same_instant).unwrap();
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
    let card = laptop.add_card(&deck, "Q", "A", at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    phone.delete_card(&card, at(MORNING + MINUTE)).unwrap();
    phone.sync(&mut server).unwrap();
    laptop.sync(&mut server).unwrap();

    assert_eq!(laptop.next_card(None, at(MORNING)).unwrap(), None);
    assert_converged(&laptop, &phone);
}

#[test]
fn nested_decks_sync_in_any_order() {
    let (mut server, mut laptop, mut phone) = setup();
    let parent = laptop.create_deck("Languages", None, at(MORNING)).unwrap();
    let child = laptop.create_deck("Japanese", Some(&parent), at(MORNING)).unwrap();
    laptop.add_card(&child, "猫", "cat", at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();
    phone.sync(&mut server).unwrap();

    assert_eq!(phone.study_counts(Some(&parent), at(MORNING)).unwrap(), StudyCounts { due: 0, new: 1 });
}

#[test]
fn nothing_is_pushed_twice() {
    let (mut server, mut laptop, _) = setup();
    let deck = laptop.create_deck("D", None, at(MORNING)).unwrap();
    laptop.add_card(&deck, "Q", "A", at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();

    assert_eq!(laptop.sync(&mut server).unwrap().pushed, 0);
    assert!(laptop.pending_changes().unwrap().is_empty());
}

#[test]
fn synced_reviews_cannot_be_undone() {
    let (mut server, mut laptop, _) = setup();
    let deck = laptop.create_deck("D", None, at(MORNING)).unwrap();
    let card = laptop.add_card(&deck, "Q", "A", at(MORNING)).unwrap();
    laptop.answer(&card, Answer::Knew, at(MORNING)).unwrap();
    laptop.sync(&mut server).unwrap();

    assert_eq!(laptop.undo_last_review().unwrap(), None);
    assert_converged(&laptop, &server.0);
}

#[test]
fn cards_created_on_the_server_reach_clients() {
    // How cards added through MCP will arrive on devices.
    let (mut server, mut laptop, _) = setup();
    let deck = server.0.create_deck("From Claude", None, at(MORNING)).unwrap();
    server.0.add_card(&deck, "Q", "A", at(MORNING)).unwrap();

    laptop.sync(&mut server).unwrap();
    assert_eq!(laptop.next_card(None, at(MORNING)).unwrap().unwrap().front, "Q");
}
