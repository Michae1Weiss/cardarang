// The collection behind the `Core` actor, so no SQLite call runs on the main thread, and
// `Library`, the state the screens observe. The collection is closed while the app is in the
// background: iOS terminates a suspended app that holds a lock on a file in a shared container.
// Rules: docs/adr/0009-apple-apps.md

import Foundation
import UIKit

actor Core {
    static let appGroup = "group.my.w84.Cardarang"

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
        guard
            let container = FileManager.default.containerURL(
                forSecurityApplicationGroupIdentifier: appGroup)
        else { return nil }
        let folder = container.appending(path: "Library/Application Support", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        return folder.appending(path: "collection.sqlite").path(percentEncoded: false)
    }
}

extension Now {
    static var current: Now {
        let date = Date()
        return Now(
            ms: Int64((date.timeIntervalSince1970 * 1000).rounded()),
            utcOffsetSecs: Int32(TimeZone.current.secondsFromGMT(for: date)))
    }
}

@MainActor
@Observable
final class Library {
    /// `nil` when there is no place for the collection; `failure` says why.
    let core: Core?
    /// Today's cards across all decks; `nil` until first loaded.
    private(set) var counts: StudyCounts?
    /// Every deck, sorted by name; the tree is in each deck's `parent`.
    private(set) var decks: [Deck] = []
    /// Today's cards per deck id, sub-decks included.
    private(set) var deckCounts: [String: StudyCounts] = [:]
    /// A message for the screen, set by the last call that failed.
    private(set) var failure: String?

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
                }
            }
        }
        await refresh()
    }

    func refresh() async {
        struct Overview: Sendable {
            var total: StudyCounts
            var decks: [Deck]
            var counts: [String: StudyCounts]
        }
        let overview = await run { collection in
            let now = Now.current
            let decks = try collection.decks()
            var counts: [String: StudyCounts] = [:]
            for deck in decks {
                counts[deck.id] = try collection.studyCounts(scope: deck.id, now: now)
            }
            return Overview(total: try collection.studyCounts(scope: nil, now: now), decks: decks, counts: counts)
        }
        if let overview {
            counts = overview.total
            decks = overview.decks
            deckCounts = overview.counts
        }
    }

    func children(of parent: String?) -> [Deck] {
        decks.filter { $0.parent == parent }
    }

    func deck(_ id: String) -> Deck? {
        decks.first { $0.id == id }
    }

    /// The deck's name after its parents' names, as in "German / Everyday".
    func path(of deck: Deck) -> String {
        var names = [deck.name]
        var parent = deck.parent.flatMap(self.deck)
        while let next = parent, names.count < decks.count {
            names.insert(next.name, at: 0)
            parent = next.parent.flatMap(self.deck)
        }
        return names.joined(separator: " / ")
    }

    /// Decks that `deck` may move under: every deck but itself and its own sub-decks.
    func moveTargets(for deck: Deck) -> [Deck] {
        var inside: Set<String> = [deck.id]
        var grew = true
        while grew {
            grew = false
            for candidate in decks where !inside.contains(candidate.id) {
                if let parent = candidate.parent, inside.contains(parent) {
                    inside.insert(candidate.id)
                    grew = true
                }
            }
        }
        return decks.filter { !inside.contains($0.id) }.sorted { path(of: $0) < path(of: $1) }
    }

    /// `nil` when the name was empty or the core refused.
    @discardableResult
    func createDeck(_ name: String, parent: String?) async -> String? {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        let id = await run { try $0.createDeck(name: name, parent: parent, now: .current) }
        await refresh()
        return id
    }

    func renameDeck(_ id: String, to name: String) async {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return }
        _ = await run { try $0.renameDeck(id: id, name: name, now: .current) }
        await refresh()
    }

    func moveDeck(_ id: String, under parent: String?) async {
        _ = await run { try $0.moveDeck(id: id, parent: parent, now: .current) }
        await refresh()
    }

    func deleteDeck(_ id: String) async {
        _ = await run { try $0.deleteDeck(id: id, now: .current) }
        await refresh()
    }

    /// Closes the collection before iOS suspends the app, within a background task.
    func enterBackground() {
        guard let core else { return }
        let task = UIApplication.shared.beginBackgroundTask(withName: "Close the collection")
        Task {
            await core.suspend()
            UIApplication.shared.endBackgroundTask(task)
        }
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
        case CardarangError.NewerCollection:
            "This collection was written by a newer version of Cardarang. Update the app."
        case let CardarangError.Internal(message):
            "Something went wrong: \(message)"
        default:
            "Something went wrong: \(error.localizedDescription)"
        }
    }
}
