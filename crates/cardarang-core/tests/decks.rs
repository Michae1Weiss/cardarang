//! How a deck looks: its colour and symbol (ADR 0013).

use cardarang_core::{Collection, DECK_COLORS, Error, Now};

/// 2026-11-23 08:00 CET.
const MORNING: i64 = 1_795_417_200_000;

fn at(ms: i64) -> Now {
    Now::new(ms, 3600)
}

#[test]
fn a_new_deck_has_a_colour_and_no_symbol() {
    let col = Collection::open_in_memory().unwrap();
    col.create_deck("German", None, at(MORNING)).unwrap();
    let deck = &col.decks().unwrap()[0];
    assert!(DECK_COLORS.contains(&deck.color.as_str()));
    assert_ne!(deck.color, "gray", "gray is left for the learner to pick");
    assert_eq!(deck.symbol, "");
    // Derived from the id, so it stays the same.
    assert_eq!(col.decks().unwrap()[0].color, deck.color);
}

#[test]
fn new_decks_get_different_colours() {
    let col = Collection::open_in_memory().unwrap();
    for name in ["German", "English", "Idioms", "Words", "Sayings", "Verbs"] {
        col.create_deck(name, None, at(MORNING)).unwrap();
    }
    let mut colors: Vec<String> = col.decks().unwrap().into_iter().map(|d| d.color).collect();
    colors.sort();
    colors.dedup();
    assert!(colors.len() > 1, "six decks all {colors:?}");
}

#[test]
fn a_chosen_style_is_kept() {
    let col = Collection::open_in_memory().unwrap();
    let id = col.create_deck("German", None, at(MORNING)).unwrap();
    col.set_deck_style(&id, "orange", "🇩🇪", at(MORNING + 1000))
        .unwrap();
    let deck = &col.decks().unwrap()[0];
    assert_eq!(
        (deck.color.as_str(), deck.symbol.as_str()),
        ("orange", "🇩🇪")
    );

    col.set_deck_style(&id, "gray", "", at(MORNING + 2000))
        .unwrap();
    let deck = &col.decks().unwrap()[0];
    assert_eq!((deck.color.as_str(), deck.symbol.as_str()), ("gray", ""));
}

#[test]
fn an_unknown_colour_or_a_long_symbol_is_refused() {
    let col = Collection::open_in_memory().unwrap();
    let id = col.create_deck("German", None, at(MORNING)).unwrap();
    assert!(matches!(
        col.set_deck_style(&id, "chartreuse", "", at(MORNING)),
        Err(Error::UnknownColor(_))
    ));
    assert!(matches!(
        col.set_deck_style(
            &id,
            "red",
            "this is a sentence and not one emoji",
            at(MORNING)
        ),
        Err(Error::SymbolTooLong)
    ));
}
