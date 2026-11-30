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
    /// `CARDARANG_SEED=replace` deletes every deck first; `CARDARANG_SEED=history` adds more words
    /// and seven weeks of studying them, for the Progress tab.
    static let seed = environment["CARDARANG_SEED"].flatMap { ["1", "replace", "history"].contains($0) ? $0 : nil }
    /// `CARDARANG_OPEN=study` starts in a session.
    static let openStudy = environment["CARDARANG_OPEN"] == "study"
    /// `CARDARANG_OPEN=capture` starts with the capture sheet.
    static let openCapture = environment["CARDARANG_OPEN"] == "capture"
    /// `CARDARANG_OPEN=trash` starts on Recently Deleted.
    static let openTrash = environment["CARDARANG_OPEN"] == "trash"
    /// `CARDARANG_OPEN=progress` starts on the Progress tab; `progress:studied`, `progress:coming`
    /// and `progress:remembered` on a measure's page.
    static let openProgress: Route? = {
        switch environment["CARDARANG_OPEN"] {
        case "progress:studied": .measure(.studied)
        case "progress:coming": .measure(.comingUp)
        case "progress:remembered": .measure(.remembered)
        default: nil
        }
    }()
    static let openProgressTab = environment["CARDARANG_OPEN"]?.hasPrefix("progress") == true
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

    /// Forty more words and seven weeks of sessions before today: most days studied, now and
    /// then one skipped, about one answer in eight Forgot.
    static func seedHistory(_ collection: CardCollection) throws {
        let now = Now.current
        let day: Int64 = 86_400_000
        let start = Now(ms: now.ms - 49 * day, utcOffsetSecs: now.utcOffsetSecs)
        let words = try collection.createDeck(name: "Words", parent: nil, now: start)
        for (front, back) in [
            ("der Apfel", "the apple"), ("die Brücke", "the bridge"), ("der Schlüssel", "the key"),
            ("das Fenster", "the window"), ("die Wolke", "the cloud"), ("der Wald", "the forest"),
            ("die Stadt", "the city"), ("das Gewitter", "the thunderstorm"), ("der Löffel", "the spoon"),
            ("die Gabel", "the fork"), ("das Messer", "the knife"), ("der Teller", "the plate"),
            ("die Tasse", "the cup"), ("der Stuhl", "the chair"), ("der Tisch", "the table"),
            ("die Lampe", "the lamp"), ("das Kissen", "the pillow"), ("die Decke", "the blanket"),
            ("der Spiegel", "the mirror"), ("die Treppe", "the stairs"), ("der Keller", "the cellar"),
            ("das Dach", "the roof"), ("die Wand", "the wall"), ("der Boden", "the floor"),
            ("die Tür", "the door"), ("der Garten", "the garden"), ("die Blume", "the flower"),
            ("der Baum", "the tree"), ("das Blatt", "the leaf"), ("die Wiese", "the meadow"),
            ("der Fluss", "the river"), ("der See", "the lake"), ("das Meer", "the sea"),
            ("der Berg", "the mountain"), ("das Tal", "the valley"), ("die Insel", "the island"),
            ("der Strand", "the beach"), ("die Welle", "the wave"), ("der Sand", "the sand"),
            ("der Himmel", "the sky"),
        ] {
            _ = try collection.addCard(deck: words, front: Side(text: front, media: []),
                                       back: Side(text: back, media: []), now: start)
        }
        var grade = 7
        for daysAgo in stride(from: 49, through: 1, by: -1) where daysAgo % 9 != 4 {
            var time = Now(ms: now.ms - Int64(daysAgo) * day - 2 * 3_600_000, utcOffsetSecs: now.utcOffsetSecs)
            while let card = try collection.nextCard(scope: nil, now: time) {
                grade = (grade * 5 + 3) % 16
                _ = try collection.answer(card: card.id, answer: grade < 2 ? .forgot : .knew, now: time)
                time = Now(ms: time.ms + 20_000, utcOffsetSecs: time.utcOffsetSecs)
            }
        }
    }
}
