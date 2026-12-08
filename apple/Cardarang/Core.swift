// The collection behind the `Core` actor, so no SQLite call runs on the main thread, and
// `Library`, the state the screens observe. The collection is closed while the app is in the
// background: iOS terminates a suspended app that holds a lock on a file in a shared container.
// Rules: docs/adr/0009-apple-apps.md

import Foundation
#if canImport(UIKit)
import UIKit
#endif

actor Core {
    private let path: String
    private var collection: CardCollection?
    /// While set, every `run` closes the collection again before it returns.
    private var suspended = false

    init(path: String) {
        self.path = path
    }

    /// Runs `body` on the collection, opening it first if it is closed.
    func run<T: Sendable>(_ body: @Sendable (CardCollection) throws -> T) throws -> T {
        let collection = try self.collection ?? CardCollection.open(path: path)
        self.collection = suspended ? nil : collection
        return try body(collection)
    }

    /// Closes the collection: the actor holds the only reference to it.
    func suspend() {
        suspended = true
        collection = nil
    }

    func resume() {
        suspended = false
    }

    /// `collection.sqlite` in the App Group container, or `CARDARANG_DATA` in Debug builds;
    /// `nil` when the app was signed without the App Group.
    static func defaultPath() -> String? {
        if let path = Debug.dataPath {
            return path
        }
        return AppGroup.collectionPath()
    }
}

/// A medium and the file that holds it.
struct MediaFile: Sendable {
    let media: Media
    let url: URL
}

/// A scope's cards for a study button: what a session would show now, and the rest of today.
struct Outlook: Sendable {
    let ready: StudyCounts
    let today: StudyCounts

    var readyCount: Int { Int(ready.due + ready.new) }
    /// Cards due later today that a session cannot show yet.
    var laterToday: Int { max(0, Int(today.due + today.new) - readyCount) }
}

@MainActor
@Observable
final class Library {
    /// `nil` when there is no place for the collection; `failure` says why.
    let core: Core?
    /// Every deck's cards together; `nil` until first loaded.
    private(set) var outlook: Outlook?
    /// Every deck, sorted by name; the tree is in each deck's `parent`.
    private(set) var decks: [Deck] = []
    /// Per deck id.
    private(set) var deckOutlooks: [String: Outlook] = [:]
    /// Cards Recently Deleted offers.
    private(set) var deletedCount = 0
    /// Cards per deck id, drafts included: the number on a deck's row, as Reminders counts a
    /// list's items.
    private(set) var deckCardCounts: [String: Int] = [:]
    /// A message for the screen, set by the last call that failed.
    private(set) var failure: String?
    /// Media never change, so each is looked up once.
    @ObservationIgnored private var mediaFiles: [String: MediaFile] = [:]

    init() {
        if let path = Core.defaultPath() {
            core = Core(path: path)
        } else {
            core = nil
            failure = "The app was built without access to its App Group."
        }
    }

    /// Runs `body` on the collection; on failure sets `failure` and returns `nil`.
    func run<T: Sendable>(_ body: @Sendable @escaping (CardCollection) throws -> T) async -> T? {
        guard let core else { return nil }
        do {
            let value = try await core.run(body)
            failure = nil
            return value
        } catch {
            failure = Self.message(error)
            return nil
        }
    }

    func start() async {
        if let seed = Debug.seed {
            _ = await run { collection in
                if seed == "replace" {
                    for deck in try collection.decks() where deck.parent == nil {
                        try collection.deleteDeck(id: deck.id, now: .current)
                    }
                }
                if try collection.decks().isEmpty {
                    try Debug.seedSampleDecks(collection)
                    if seed == "history" { try Debug.seedHistory(collection) }
                }
            }
        }
        // Decks are one level here (PRODUCT.md 4.3): sub-decks from before, or from another
        // device, become decks of their own, cards and all.
        _ = await run { collection in
            for deck in try collection.decks() where deck.parent != nil {
                try collection.moveDeck(id: deck.id, parent: nil, now: .current)
            }
        }
        await refresh()
    }

    /// A year back and a month ahead.
    func progress() async -> Progress? {
        await run { try $0.progress(now: .current, pastDays: 366, comingDays: 31) }
    }

    func refresh() async {
        struct Overview: Sendable {
            var total: Outlook
            var decks: [Deck]
            var outlooks: [String: Outlook]
            var deleted: Int
            var cards: [String: Int]
        }
        let overview = await run { collection in
            let now = Now.current
            func outlook(_ scope: String?) throws -> Outlook {
                Outlook(ready: try collection.readyCounts(scope: scope, now: now),
                        today: try collection.studyCounts(scope: scope, now: now))
            }
            let decks = try collection.decks()
            var outlooks: [String: Outlook] = [:]
            var cards: [String: Int] = [:]
            for deck in decks {
                outlooks[deck.id] = try outlook(deck.id)
                cards[deck.id] = Int(try collection.cardCount(scope: deck.id))
            }
            let since = now.ms - Int64(TrashPage.days) * 86_400_000
            return Overview(total: try outlook(nil), decks: decks, outlooks: outlooks,
                            deleted: try collection.deletedCards(sinceMs: since).count,
                            cards: cards)
        }
        if let overview {
            outlook = overview.total
            decks = overview.decks
            deckOutlooks = overview.outlooks
            deletedCount = overview.deleted
            deckCardCounts = overview.cards
        }
    }

    func deck(_ id: String) -> Deck? {
        decks.first { $0.id == id }
    }

    /// The deck's name after its parents' names, as in "German / Everyday".
    func path(of deck: Deck) -> String {
        DeckChoice.path(of: deck, in: decks)
    }

    /// `nil` when the name was empty or the core refused.
    @discardableResult
    func createDeck(_ name: String) async -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let id = await run { try $0.createDeck(name: name, parent: nil, now: .current) }
        await refresh()
        return id
    }

    func setDeckStyle(_ id: String, color: String, symbol: String) async {
        _ = await run { try $0.setDeckStyle(id: id, color: color, symbol: symbol, now: .current) }
        await refresh()
    }

    func renameDeck(_ id: String, to name: String) async {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        _ = await run { try $0.renameDeck(id: id, name: name, now: .current) }
        await refresh()
    }

    /// The file if it was looked up before.
    func cachedMediaFile(_ id: String) -> MediaFile? { mediaFiles[id] }

    func mediaFile(_ id: String) async -> MediaFile? {
        if let file = mediaFiles[id] { return file }
        let file = await run { collection -> MediaFile? in
            guard let path = try collection.mediaPath(id: id) else { return nil }
            return MediaFile(media: try collection.media(id: id), url: URL(fileURLWithPath: path))
        } ?? nil
        mediaFiles[id] = file
        return file
    }

    /// Stores picked bytes as a medium; `nil` when they are no format a card can hold.
    func addMedia(_ data: Data) async -> String? {
        guard let prepared = MediaImport.prepared(data) else {
            failure = "Cards hold pictures (PNG, JPEG, GIF, WebP), sound (MP3, M4A) and video (MP4)."
            return nil
        }
        return await run { try $0.addMedia(bytes: prepared, now: .current) }
    }

    /// Saves a captured front as a draft in `deck`, which becomes the last deck used.
    func addDraft(_ front: String, in deck: String?) async -> Bool {
        guard let deck = deck ?? DeckChoice.preferred(in: DeckChoice.all(decks)) else { return false }
        let added = await run { collection in
            try collection.addCard(deck: deck, front: Side(text: front, media: []),
                                   back: Side(text: "", media: []), now: .current)
        }
        guard added != nil else { return false }
        AppGroup.lastDeck = deck
        await refresh()
        return true
    }

    func deleteDeck(_ id: String) async {
        _ = await run { try $0.deleteDeck(id: id, now: .current) }
        await refresh()
    }

    /// Closes the collection before iOS suspends the app, within a background task.
    func enterBackground() {
        guard let core else { return }
        #if os(iOS)
        let task = UIApplication.shared.beginBackgroundTask(withName: "Close the collection")
        Task {
            await core.suspend()
            UIApplication.shared.endBackgroundTask(task)
        }
        #else
        Task { await core.suspend() }
        #endif
    }

    func enterForeground() {
        guard let core else { return }
        Task {
            await core.resume()
            await refresh()
        }
    }

    private static func message(_ error: Error) -> String {
        switch error {
        case CardarangError.DeckIntoItself:
            "A deck can't move into itself or one of its sub-decks."
        case CardarangError.MediaTooLarge:
            "A card's picture, sound or video can be at most 25 MB."
        case CardarangError.UnsupportedMedia:
            "Cards hold pictures (PNG, JPEG, GIF, WebP), sound (MP3, M4A) and video (MP4)."
        case CardarangError.NewerCollection:
            "This collection was written by a newer version of Cardarang. Update the app."
        case let CardarangError.Internal(message):
            "Something went wrong: \(message)"
        default:
            "Something went wrong: \(error.localizedDescription)"
        }
    }
}
