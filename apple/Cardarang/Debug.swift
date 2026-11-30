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
    /// `CARDARANG_SEED=1` fills a collection without decks with the sample decks;
    /// `CARDARANG_SEED=replace` deletes every deck first.
    static let seed = environment["CARDARANG_SEED"].flatMap { ["1", "replace"].contains($0) ? $0 : nil }
    /// `CARDARANG_OPEN=study` starts in a session.
    static let openStudy = environment["CARDARANG_OPEN"] == "study"
    /// `CARDARANG_OPEN=capture` starts with the capture sheet.
    static let openCapture = environment["CARDARANG_OPEN"] == "capture"
    /// `CARDARANG_OPEN=trash` starts on Recently Deleted.
    static let openTrash = environment["CARDARANG_OPEN"] == "trash"
    /// `CARDARANG_OPEN=deck:<name>` starts on that deck's page.
    static let openDeck = environment["CARDARANG_OPEN"].flatMap { open in
        open.hasPrefix("deck:") ? String(open.dropFirst(5)) : nil
    }
    /// `CARDARANG_REVEAL=1` uncovers the first card.
    static let reveal = environment["CARDARANG_REVEAL"] == "1"
    /// `CARDARANG_DRAG=<points>` holds the first card dragged that far, negative to the left.
    static let drag = environment["CARDARANG_DRAG"].flatMap(Double.init) ?? 0

    /// The decks of the core's `seed` example, so every front end shows the same samples.
    static func seedSampleDecks(_ collection: CardCollection) throws {
        let now = Now.current
        func side(_ text: String) -> Side { Side(text: text, media: []) }
        func add(_ deck: String, _ front: String, _ back: String, at time: Now = now) throws -> String {
            try collection.addCard(deck: deck, front: side(front), back: side(back), now: time)
        }

        let german = try collection.createDeck(name: "German", parent: nil, now: now)
        let everyday = try collection.createDeck(name: "Everyday", parent: german, now: now)
        let sayings = try collection.createDeck(name: "Sayings", parent: german, now: now)
        let english = try collection.createDeck(name: "English", parent: nil, now: now)
        let idioms = try collection.createDeck(name: "Idioms", parent: english, now: now)
        for (deck, front, back) in [
            (everyday, "die Ausrede", "the excuse"),
            (everyday, "Feierabend", "the *end* of the working day\n<u>after work</u>"),
            (everyday, "sich etwas einbilden", "to imagine something that **isn't** true"),
            (everyday, "verschlimmbessern", "to make something worse by trying to improve it"),
            (everyday, "das Fernweh", ""),
            (sayings, "Das ist mir Wurst.", "I don't care."),
            (sayings, "Ich verstehe nur Bahnhof.", "It's all Greek to me."),
            (idioms, "to bite the bullet", "in den sauren Apfel beißen"),
            (idioms, "a piece of cake", "ein Kinderspiel"),
            (idioms, "to become", "- werden\n- *not* bekommen (= to get)"),
        ] {
            _ = try add(deck, front, back)
        }
        let forgotten = try add(idioms, "to call it a day", "Feierabend machen")
        let earlier = Now(ms: now.ms - 600_000, utcOffsetSecs: now.utcOffsetSecs)
        _ = try collection.answer(card: forgotten, answer: .forgot, now: earlier)
    }
}
