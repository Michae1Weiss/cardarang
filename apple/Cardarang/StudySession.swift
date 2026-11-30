// A study session's state: the cards answered so far, which one is shown again after going
// back, and the core's next card. Grades are stored at once; going back never undoes one,
// grading a card again the other way replaces it in its slot (ADR 0007).

import Foundation

@MainActor
@Observable
final class StudySession {
    struct Answered {
        let card: Card
        /// The review slot the answer was stored in, for `regrade`.
        let slot: String
        var answer: Answer
    }

    /// What the screen shows: a card, and its grade when it was answered before.
    struct Face: Equatable {
        let card: Card
        let answer: Answer?
        /// Differs for every showing, even of the same card, so each gets its own view.
        let token = UUID()

        static func == (a: Face, b: Face) -> Bool { a.token == b.token }
    }

    private let library: Library
    /// The deck studied with its sub-decks; `nil` for every deck.
    private let scope: String?
    private(set) var history: [Answered] = []
    /// The index in `history` of the card shown again; `nil` shows `live`.
    private(set) var position: Int?
    /// The core's next card; `nil` when nothing is left for now.
    private(set) var live: Card?
    /// Cards a session would still show, the current one included, as of the last answer.
    private(set) var ready = 0
    /// What follows the shown card, drawn underneath it.
    private(set) var underneath: Face?

    init(library: Library, scope: String?) {
        self.library = library
        self.scope = scope
    }

    var face: Face? { face(at: position) }

    /// The answered card at `index`, or the live card when `index` is past the answered ones.
    private func face(at index: Int?) -> Face? {
        if let index, index < history.count {
            return Face(card: history[index].card, answer: history[index].answer)
        }
        return live.map { Face(card: $0, answer: nil) }
    }

    var canGoBack: Bool { (position ?? history.count) > 0 }

    /// The shown card's place in the session and the session's length so far; the length grows
    /// when a forgotten card comes back.
    var progress: (index: Int, total: Int)? {
        guard face != nil else { return nil }
        return ((position ?? history.count) + 1, history.count + ready)
    }

    private func countReady() async {
        let scope = scope
        if let counts = await library.run({ try $0.readyCounts(scope: scope, now: .current) }) {
            ready = Int(counts.due + counts.new)
        }
    }

    func start() async {
        let scope = scope
        if let next = await library.run({ try $0.nextCard(scope: scope, now: .current) }) {
            live = next
        }
        await countReady()
        await findUnderneath()
    }

    /// Grades the shown card and moves on: to the next answered card when going forward again
    /// after going back, else to the core's next card.
    func grade(_ answer: Answer) async {
        if let position {
            let entry = history[position]
            if entry.answer != answer {
                let scope = scope
                let stored = await library.run { collection in
                    try collection.regrade(slot: entry.slot, answer: answer, now: .current)
                    return try collection.nextCard(scope: scope, now: .current)
                }
                guard let stored else { return }
                history[position].answer = answer
                live = stored
            }
            self.position = position + 1 < history.count ? position + 1 : nil
            await countReady()
            await findUnderneath()
        } else if let card = live {
            let scope = scope
            let stored = await library.run { collection in
                let slot = try collection.answer(card: card.id, answer: answer, now: .current)
                return (slot, try collection.nextCard(scope: scope, now: .current))
            }
            guard let (slot, next) = stored else { return }
            history.append(Answered(card: card, slot: slot, answer: answer))
            live = next
            await countReady()
            await findUnderneath()
        }
    }

    func back() {
        guard canGoBack else { return }
        let previous = (position ?? history.count) - 1
        position = previous
        underneath = face(at: previous + 1)
    }

    /// Going forward through answered cards, the next is known; on the live card the core
    /// guesses which card follows it.
    private func findUnderneath() async {
        if let position {
            underneath = face(at: position + 1)
        } else if let live {
            let shown = live.id
            let scope = scope
            let next = await library.run { try $0.nextCardAfter(scope: scope, shown: shown, now: .current) } ?? nil
            underneath = next.map { Face(card: $0, answer: nil) }
        } else {
            underneath = nil
        }
    }
}
