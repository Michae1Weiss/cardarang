//! Fills a collection with sample decks for development and screenshots:
//! `cargo run -p cardarang-core --example seed -- /tmp/demo.sqlite`
//! The same decks as the Apple app's `Debug.seedSampleDecks`; English and German only.

use cardarang_core::{Answer, Collection, Now, Side};

fn main() {
    let path = std::env::args().nth(1).expect("usage: seed <collection.sqlite>");
    let _ = std::fs::remove_file(&path);
    let mut col = Collection::open(path.as_ref()).unwrap();
    let now = Now::new(
        std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_millis() as i64,
        3600,
    );

    let german = col.create_deck("German", None, now).unwrap();
    let everyday = col.create_deck("Everyday", Some(&german), now).unwrap();
    let sayings = col.create_deck("Sayings", Some(&german), now).unwrap();
    let english = col.create_deck("English", None, now).unwrap();
    let idioms = col.create_deck("Idioms", Some(&english), now).unwrap();

    for (deck, front, back) in [
        (&everyday, "die Ausrede", "the excuse"),
        (&everyday, "Feierabend", "the *end* of the working day\n<u>after work</u>"),
        (&everyday, "sich etwas einbilden", "to imagine something that **isn't** true"),
        (&everyday, "verschlimmbessern", "to make something worse by trying to improve it"),
        (&everyday, "das Fernweh", ""),
        (&sayings, "Das ist mir Wurst.", "I don't care."),
        (&sayings, "Ich verstehe nur Bahnhof.", "It's all Greek to me."),
        (&idioms, "to bite the bullet", "in den sauren Apfel beißen"),
        (&idioms, "a piece of cake", "ein Kinderspiel"),
        (&idioms, "to become", "- werden\n- *not* bekommen (= to get)"),
    ] {
        col.add_card(deck, &Side::text(front), &Side::text(back), now).unwrap();
    }
    let forgotten = col.add_card(&idioms, &Side::text("to call it a day"), &Side::text("Feierabend machen"), now).unwrap();
    col.answer(&forgotten, Answer::Forgot, Now::new(now.ms - 600_000, now.utc_offset_secs)).unwrap();
    println!("seeded {path}");
}
