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
        if let counts = await run({ try $0.studyCounts(scope: nil, now: .current) }) {
            self.counts = counts
        }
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
        case CardarangError.NewerCollection:
            "This collection was written by a newer version of Cardarang. Update the app."
        case let CardarangError.Internal(message):
            "Something went wrong: \(message)"
        default:
            "Something went wrong: \(error.localizedDescription)"
        }
    }
}
