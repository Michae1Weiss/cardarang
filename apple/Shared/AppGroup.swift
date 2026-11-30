// What the app and its share extension share through the App Group (ADR 0010): the collection's
// place, the deck drafts land in, and the deck list a capture form offers.

import Foundation

enum AppGroup {
    static let id = "group.my.w84.Cardarang"

    /// `collection.sqlite` in the App Group container; `nil` when the target was signed without
    /// the App Group.
    static func collectionPath() -> String? {
        guard let container = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: id)
        else { return nil }
        let folder = container.appending(path: "Library/Application Support", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "collection.sqlite").path(percentEncoded: false)
    }

    /// The deck opened or written to last, where a captured draft lands unless another is picked.
    static var lastDeck: String? {
        get { UserDefaults(suiteName: id)?.string(forKey: "lastDeck") }
        set { UserDefaults(suiteName: id)?.set(newValue, forKey: "lastDeck") }
    }
}

/// A deck as a capture form offers it: its name after its parents' names.
struct DeckChoice: Identifiable, Hashable, Sendable {
    let id: String
    let path: String

    /// Every deck, sorted by path.
    static func all(_ decks: [Deck]) -> [DeckChoice] {
        decks.map { DeckChoice(id: $0.id, path: path(of: $0, in: decks)) }.sorted { $0.path < $1.path }
    }

    /// "German / Everyday" for Everyday under German.
    static func path(of deck: Deck, in decks: [Deck]) -> String {
        var names = [deck.name]
        var parent = deck.parent.flatMap { id in decks.first { $0.id == id } }
        while let next = parent, names.count < decks.count {
            names.insert(next.name, at: 0)
            parent = next.parent.flatMap { id in decks.first { $0.id == id } }
        }
        return names.joined(separator: " / ")
    }

    /// The last deck used while it exists, else the first.
    static func preferred(in choices: [DeckChoice]) -> String? {
        let last = AppGroup.lastDeck
        return choices.first { $0.id == last }?.id ?? choices.first?.id
    }
}

/// Drafts written from outside the app: the collection is opened for the write and closed again
/// (ADR 0010).
enum Drafts {
    static func decks() throws -> [DeckChoice] {
        DeckChoice.all(try open().decks())
    }

    /// Saves `front` as a draft in `deck`, or in the preferred deck when `nil`; a collection
    /// without decks gets an "Inbox" deck for it.
    static func save(_ front: String, in deck: String?) throws {
        let collection = try open()
        let now = Now.current
        let target: String
        if let deck {
            target = deck
        } else if let preferred = DeckChoice.preferred(in: DeckChoice.all(try collection.decks())) {
            target = preferred
        } else {
            target = try collection.createDeck(name: "Inbox", parent: nil, now: now)
        }
        _ = try collection.addCard(deck: target, front: Side(text: front, media: []),
                                   back: Side(text: "", media: []), now: now)
        AppGroup.lastDeck = target
    }

    private static func open() throws -> CardCollection {
        guard let path = AppGroup.collectionPath() else { throw CaptureError.noAppGroup }
        return try CardCollection.open(path: path)
    }
}

enum CaptureError: Error {
    case noAppGroup
}

extension Now {
    static var current: Now {
        let date = Date()
        return Now(
            ms: Int64((date.timeIntervalSince1970 * 1000).rounded()),
            utcOffsetSecs: Int32(TimeZone.current.secondsFromGMT(for: date)))
    }
}
