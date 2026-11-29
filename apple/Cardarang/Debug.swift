// Environment switches for development, Debug builds only, as in the Linux app's debug.rs.
// In the simulator: `SIMCTL_CHILD_CARDARANG_OPEN=study xcrun simctl launch …`; on the iPhone:
// `xcrun devicectl device process launch --environment-variables '{"CARDARANG_SEED":"1"}' …`.

import Foundation

enum Debug {
    #if DEBUG
    private static let environment = ProcessInfo.processInfo.environment
    #else
    private static let environment: [String: String] = [:]
    #endif

    /// `CARDARANG_DATA=<path>` opens that collection instead of the App Group's.
    static let dataPath = environment["CARDARANG_DATA"]
    /// `CARDARANG_SEED=1` fills a collection without decks with the sample decks.
    static let seed = environment["CARDARANG_SEED"] == "1"
    /// `CARDARANG_OPEN=study` starts in a session.
    static let openStudy = environment["CARDARANG_OPEN"] == "study"
    /// `CARDARANG_REVEAL=1` uncovers the first card.
    static let reveal = environment["CARDARANG_REVEAL"] == "1"
    /// `CARDARANG_DRAG=<points>` holds the first card dragged that far, negative to the left.
    static let drag = environment["CARDARANG_DRAG"].flatMap(Double.init) ?? 0

    /// The decks of the core's `seed` example, so every front end shows the same samples.
    static func seedSampleDecks(_ collection: CardCollection) throws {
        let now = Now.current
        func side(_ text: String) -> Side { Side(text: text, media: []) }
        func add(_ deck: String, _ cards: [(String, String)]) throws {
            for (front, back) in cards {
                _ = try collection.addCard(deck: deck, front: side(front), back: side(back), now: now)
            }
        }

        let languages = try collection.createDeck(name: "Languages", parent: nil, now: now)
        let japanese = try collection.createDeck(name: "Japanese", parent: languages, now: now)
        let german = try collection.createDeck(name: "German", parent: languages, now: now)
        let rust = try collection.createDeck(name: "Rust", parent: nil, now: now)
        try add(japanese, [
            ("ありがとう", "Thank you"),
            ("すみません", "Excuse me / I'm sorry"),
            ("猫", "Cat"),
            ("おはようございます", "Good morning"),
        ])
        try add(german, [
            ("die Eichhörnchen", "the **squirrels**"),
            ("Feierabend", "the *end* of the working day\n<u>after work</u>"),
            ("das Fernweh", ""),
        ])
        try add(rust, [
            ("What does the borrow checker guarantee?", "- no data races\n- no dangling references"),
            ("What is `Rc<RefCell<T>>` for?", "Shared ownership with interior mutability on a single thread"),
        ])
    }
}
