// Environment switches for development, Debug builds only, as in the Linux app's debug.rs.
// In the simulator: `SIMCTL_CHILD_CARDARANG_OPEN=study xcrun simctl launch …`; on the iPhone:
// `xcrun devicectl device process launch --environment-variables '{"CARDARANG_SEED":"1"}' …`.

import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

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
    /// `CARDARANG_OPEN=trash` starts on Recently Deleted; `progress` on Progress;
    /// `progress:studied`, `progress:coming` and `progress:remembered` on a measure's page.
    static let openPath: [Route] = {
        switch environment["CARDARANG_OPEN"] {
        case "trash": [.progress, .trash]
        case "progress": [.progress]
        case "progress:studied": [.progress, .measure(.studied)]
        case "progress:coming": [.progress, .measure(.comingUp)]
        case "progress:remembered": [.progress, .measure(.remembered)]
        default: []
        }
    }()
    #if os(macOS)
    /// On the Mac, the sidebar item `CARDARANG_OPEN` names: `progress`, `trash`, else Study.
    static let openSidebar: SidebarItem? = {
        switch environment["CARDARANG_OPEN"] {
        case "progress": .progress
        case "trash": .trash
        default: .study
        }
    }()
    #endif
    /// `CARDARANG_OPEN=deck:<name>` starts on that deck's page.
    static let openDeck = environment["CARDARANG_OPEN"].flatMap { open in
        open.hasPrefix("deck:") ? String(open.dropFirst(5)) : nil
    }
    /// `CARDARANG_EDIT=<front>` edits the back of the deck page's card with that front, its first
    /// picture selected.
    static let edit = environment["CARDARANG_EDIT"]
    /// `CARDARANG_REVEAL=1` uncovers the first card.
    static let reveal = environment["CARDARANG_REVEAL"] == "1"
    /// `CARDARANG_DRAG=<points>` holds the first card dragged that far, negative to the left.
    static let drag = environment["CARDARANG_DRAG"].flatMap(Double.init) ?? 0

    /// The cards of the core's `seed` example in two decks, one level as on the iPhone.
    static func seedSampleDecks(_ collection: CardCollection) throws {
        let now = Now.current
        func side(_ text: String) -> Side { Side(text: text, media: []) }
        func add(_ deck: String, _ front: String, _ back: String, at time: Now = now) throws -> String {
            try collection.addCard(deck: deck, front: side(front), back: side(back), now: time)
        }

        let german = try collection.createDeck(name: "German", parent: nil, now: now)
        let english = try collection.createDeck(name: "English", parent: nil, now: now)
        try collection.setDeckStyle(id: german, color: "orange", symbol: "🇩🇪", now: now)
        try collection.setDeckStyle(id: english, color: "blue", symbol: "🇬🇧", now: now)
        for (deck, front, back) in [
            (german, "die Ausrede", "the excuse"),
            (german, "Feierabend", "the *end* of the working day\n<u>after work</u>"),
            (german, "sich etwas einbilden", "to imagine something that **isn't** true"),
            (german, "verschlimmbessern", "to make something worse by trying to improve it"),
            (german, "das Fernweh", ""),
            (german, "Das ist mir Wurst.", "I don't care."),
            (german, "Ich verstehe nur Bahnhof.", "It's all Greek to me."),
            (english, "to bite the bullet", "in den sauren Apfel beißen"),
            (english, "a piece of cake", "ein Kinderspiel"),
            (english, "to become", "- werden\n- *not* bekommen (= to get)"),
        ] {
            _ = try add(deck, front, back)
        }
        let forgotten = try add(english, "to call it a day", "Feierabend machen")
        let earlier = Now(ms: now.ms - 600_000, utcOffsetSecs: now.utcOffsetSecs)
        _ = try collection.answer(card: forgotten, answer: .forgot, now: earlier)
    }

    /// Forty more words and seven weeks of sessions before today: most days studied, now and
    /// then one skipped, about one answer in eight Forgot.
    static func seedHistory(_ collection: CardCollection) throws {
        let now = Now.current
        try seedPictures(collection, now: now)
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

    /// A deck of cards with a tall, a wide and a small picture, one with text between two
    /// pictures, one with a row of three that wraps, one starting with a row and one with each
    /// border, for checking how pictures sit.
    private static func seedPictures(_ collection: CardCollection, now: Now) throws {
        let deck = try collection.createDeck(name: "Bilder", parent: nil, now: now)
        var ids: [String] = []
        for (front, width, height) in [("das Hochformat", 1170, 2532), ("das Querformat", 2400, 800),
                                       ("das kleine Bild", 160, 120)] {
            let id = try collection.addMedia(bytes: picture(width: width, height: height), now: now)
            ids.append(id)
            _ = try collection.addCard(deck: deck, front: Side(text: front, media: []),
                                       back: Side(text: "\(width) × \(height)", media: [id]), now: now)
        }
        let back = try sideFromParts(parts: [.text(text: "the dog"), .picture(id: ids[2], width: nil, beside: false, border: nil),
                                             .text(text: "a pet that barks"),
                                             .picture(id: ids[1], width: 240, beside: false, border: nil)])
        _ = try collection.addCard(deck: deck, front: Side(text: "der Hund", media: []), back: back, now: now)
        let row = try [(240, 320), (320, 240)].map { width, height in
            try collection.addMedia(bytes: picture(width: width, height: height), now: now)
        }
        let rowBack = try sideFromParts(parts: [.text(text: "the cats"), .picture(id: row[0], width: nil, beside: false, border: nil),
                                                .picture(id: row[1], width: nil, beside: true, border: nil),
                                                .picture(id: ids[2], width: 100, beside: true, border: nil)])
        _ = try collection.addCard(deck: deck, front: Side(text: "die Katzen", media: []), back: rowBack, now: now)
        let firstRow = try sideFromParts(parts: [.picture(id: row[1], width: 120, beside: false, border: nil),
                                                 .picture(id: ids[2], width: nil, beside: true, border: nil),
                                                 .text(text: "the birds")])
        _ = try collection.addCard(deck: deck, front: Side(text: "die Vögel", media: []), back: firstRow, now: now)
        let borders = try sideFromParts(parts: [.text(text: "a shadow, an outline and a frame"),
                                                .picture(id: row[1], width: 100, beside: false, border: .shadow),
                                                .picture(id: row[0], width: 80, beside: true, border: .outline),
                                                .picture(id: ids[2], width: 100, beside: true, border: .frame),
                                                .text(text: "and a whole one"),
                                                .picture(id: ids[1], width: 2000, beside: false, border: .frame)])
        _ = try collection.addCard(deck: deck, front: Side(text: "die Rahmen", media: []), back: borders, now: now)
    }

    /// A PNG of the given size: a diagonal gradient, so its edges and corners show.
    private static func picture(width: Int, height: Int) -> Data {
        let space = CGColorSpaceCreateDeviceRGB()
        let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
        let colors = [CGColor(red: 0.2, green: 0.5, blue: 0.9, alpha: 1), CGColor(red: 0.9, green: 0.4, blue: 0.3, alpha: 1)]
        let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 1])!
        context.drawLinearGradient(gradient, start: .zero, end: CGPoint(x: width, y: height), options: [])
        let output = NSMutableData()
        let destination = CGImageDestinationCreateWithData(output, UTType.png.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, context.makeImage()!, nil)
        CGImageDestinationFinalize(destination)
        return output as Data
    }
}
