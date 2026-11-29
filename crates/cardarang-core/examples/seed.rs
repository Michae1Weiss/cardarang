//! Fills a collection with sample decks for development and screenshots:
//! `cargo run -p cardarang-core --example seed -- /tmp/demo.sqlite`

use cardarang_core::{Answer, Collection, Now, Side};

fn main() {
    let path = std::env::args().nth(1).expect("usage: seed <collection.sqlite>");
    let _ = std::fs::remove_file(&path);
    let mut col = Collection::open(path.as_ref()).unwrap();
    let now = Now::new(
        std::time::SystemTime::now().duration_since(std::time::UNIX_EPOCH).unwrap().as_millis() as i64,
        3600,
    );

    let languages = col.create_deck("Languages", None, now).unwrap();
    let japanese = col.create_deck("Japanese", Some(&languages), now).unwrap();
    let german = col.create_deck("German", Some(&languages), now).unwrap();
    let rust = col.create_deck("Rust", None, now).unwrap();

    for (front, back) in [
        ("ありがとう", "Thank you"),
        ("すみません", "Excuse me / I'm sorry"),
        ("猫", "Cat"),
        ("おはようございます", "Good morning"),
    ] {
        col.add_card(&japanese, &Side::text(front), &Side::text(back), now).unwrap();
    }
    for (front, back) in [
        ("die Eichhörnchen", "the **squirrels**"),
        ("Feierabend", "the *end* of the working day\n<u>after work</u>"),
        ("das Fernweh", ""),
    ] {
        col.add_card(&german, &Side::text(front), &Side::text(back), now).unwrap();
    }
    let lifetime = col
        .add_card(
            &rust,
            &Side::text("What does the borrow checker guarantee?"),
            &Side::text("- no data races\n- no dangling references"),
            now,
        )
        .unwrap();
    col.add_card(
        &rust,
        &Side::text("What is `Rc<RefCell<T>>` for?"),
        &Side::text("Shared ownership with interior mutability on a single thread"),
        now,
    )
    .unwrap();
    col.answer(&lifetime, Answer::Forgot, Now::new(now.ms - 600_000, now.utc_offset_secs)).unwrap();
    println!("seeded {path}");
}
