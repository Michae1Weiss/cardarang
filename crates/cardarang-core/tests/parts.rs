use cardarang_core::{MediaId, Part, PictureBorder, Side};

fn picture(name: &str) -> MediaId {
    MediaId::of(name.as_bytes())
}

fn text(text: &str) -> Part {
    Part::Text(text.into())
}

fn pic(name: &str) -> Part {
    Part::Picture { id: picture(name), width: None, beside: false, border: None }
}

fn beside(name: &str) -> Part {
    Part::Picture { id: picture(name), width: None, beside: true, border: None }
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
    let a = Part::Picture { id: picture("a"), width: Some(120), beside: false, border: None };
    let parts = vec![text("  "), a.clone(), text(""), pic("b")];
    let side = Side::from_parts(&parts);
    assert_eq!(side.widths.get(&picture("a")), Some(&120));
    assert_eq!(side.parts(), vec![a, pic("b")]);
}

#[test]
fn a_border_stays_with_its_picture() {
    let framed = Part::Picture { id: picture("b"), width: None, beside: true, border: Some(PictureBorder::Frame) };
    let parts = vec![text("der Hund"), pic("a"), framed.clone()];
    let side = Side::from_parts(&parts);
    assert_eq!(side.borders.len(), 1);
    assert_eq!(side.borders.get(&picture("b")), Some(&PictureBorder::Frame));
    assert_eq!(side.parts(), parts);
}

#[test]
fn a_border_is_named_as_it_is_stored() {
    for border in PictureBorder::ALL {
        assert_eq!(PictureBorder::parse(border.as_str()), Some(border));
    }
    assert_eq!(PictureBorder::parse("shadow"), Some(PictureBorder::Shadow));
    assert_eq!(PictureBorder::parse("glow"), None);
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
fn a_picture_at_the_end_stays_below_text_added_later() {
    let mut side = Side::from_parts(&[text("der Hund"), pic("a")]);
    side.text.push_str("\n\nthe dog");
    assert_eq!(side.parts(), vec![text("der Hund\n\nthe dog"), pic("a")]);
}

#[test]
fn pictures_beside_each_other_make_a_row() {
    let parts = vec![text("der Hund"), pic("a"), beside("b"), beside("c"), pic("d"), beside("e"), text("the dog")];
    let side = Side::from_parts(&parts);
    assert_eq!(side.beside.len(), 3);
    assert_eq!(side.parts(), parts);
}

#[test]
fn a_picture_beside_text_or_at_the_start_stands_alone() {
    let side = Side::from_parts(&[beside("a"), text("der Hund"), beside("b"), text(" "), beside("c")]);
    assert_eq!(side.parts(), vec![pic("a"), text("der Hund"), pic("b"), beside("c")]);

    // A row the text now cuts, as another device placed it: the picture stands under the text.
    let mut side = Side::from_parts(&[text("eins"), pic("a"), beside("b"), text("zwei")]);
    side.places.insert(picture("b"), 2);
    assert_eq!(side.parts(), vec![text("eins"), pic("a"), text("zwei"), pic("b")]);
}
