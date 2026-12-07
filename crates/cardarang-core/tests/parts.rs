use cardarang_core::{MediaId, Part, Side};

fn picture(name: &str) -> MediaId {
    MediaId::of(name.as_bytes())
}

fn text(text: &str) -> Part {
    Part::Text(text.into())
}

fn pic(name: &str) -> Part {
    Part::Picture { id: picture(name), width: None }
}

#[test]
fn a_side_without_places_shows_its_pictures_after_the_text() {
    let side = Side::with_media("der Hund\n\nthe dog", vec![picture("a"), picture("b")]);
    assert_eq!(side.parts(), vec![text("der Hund\n\nthe dog"), pic("a"), pic("b")]);
    assert_eq!(Side::with_media("", vec![picture("a")]).parts(), vec![pic("a")]);
    assert_eq!(Side::text("  ").parts(), vec![]);
}

#[test]
fn parts_make_a_side_that_shows_the_same_parts() {
    let parts = vec![pic("a"), text("der Hund"), pic("b"), text("the dog\n\na pet"), pic("c"), pic("d")];
    let side = Side::from_parts(&parts);
    assert_eq!(side.text, "der Hund\n\nthe dog\n\na pet");
    assert_eq!(side.media, vec![picture("a"), picture("b"), picture("c"), picture("d")]);
    // Pictures after all the text need no place.
    assert_eq!(side.places.len(), 2);
    assert_eq!(side.parts(), parts);
}

#[test]
fn the_text_is_cut_only_where_a_picture_goes() {
    let mut side = Side::with_media("```\neins\n\nzwei\n```\n\nder Hund", vec![picture("a")]);
    side.places.insert(picture("a"), 2);
    assert_eq!(side.parts(), vec![text("```\neins\n\nzwei\n```"), pic("a"), text("der Hund")]);
}

#[test]
fn empty_texts_and_widths_survive_the_round_trip_as_they_should() {
    let parts = vec![text("  "), Part::Picture { id: picture("a"), width: Some(120) }, text(""), pic("b")];
    let side = Side::from_parts(&parts);
    assert_eq!(side.widths.get(&picture("a")), Some(&120));
    assert_eq!(side.parts(), vec![Part::Picture { id: picture("a"), width: Some(120) }, pic("b")]);
}

#[test]
fn a_place_out_of_order_or_past_the_text_is_read_safely() {
    let mut side = Side::with_media("eins\n\nzwei", vec![picture("a"), picture("b")]);
    side.places.insert(picture("a"), 2);
    side.places.insert(picture("b"), 1);
    assert_eq!(side.parts(), vec![text("eins\n\nzwei"), pic("a"), pic("b")]);
    side.places.insert(picture("a"), 9);
    assert_eq!(side.parts(), vec![text("eins\n\nzwei"), pic("a"), pic("b")]);
}

#[test]
fn a_picture_moves_past_one_paragraph_or_one_picture_at_a_time() {
    let mut side = Side::from_parts(&[text("eins\n\nzwei"), pic("a"), pic("b")]);
    assert!(side.move_picture(&picture("b"), true));
    assert_eq!(side.parts(), vec![text("eins\n\nzwei"), pic("b"), pic("a")]);
    assert!(side.move_picture(&picture("b"), true));
    assert_eq!(side.parts(), vec![text("eins"), pic("b"), text("zwei"), pic("a")]);
    assert!(side.move_picture(&picture("b"), true));
    assert_eq!(side.parts(), vec![pic("b"), text("eins\n\nzwei"), pic("a")]);
    assert!(!side.move_picture(&picture("b"), true));

    assert!(!side.move_picture(&picture("a"), false));
    assert!(side.move_picture(&picture("b"), false));
    assert_eq!(side.parts(), vec![text("eins"), pic("b"), text("zwei"), pic("a")]);
    assert!(!side.move_picture(&picture("unknown"), false));
}

#[test]
fn a_picture_at_the_end_stays_below_text_added_later() {
    let mut side = Side::from_parts(&[text("der Hund"), pic("a")]);
    side.text.push_str("\n\nthe dog");
    assert_eq!(side.parts(), vec![text("der Hund\n\nthe dog"), pic("a")]);
}
