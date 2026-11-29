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
    private(set) var history: [Answered] = []
    /// The index in `history` of the card shown again; `nil` shows `live`.
    private(set) var position: Int?
    /// The core's next card; `nil` when nothing is left for now.
    private(set) var live: Card?

    init(library: Library) {
        self.library = library
    }

    var face: Face? {
        if let position {
            return Face(card: history[position].card, answer: history[position].answer)
        }
        return live.map { Face(card: $0, answer: nil) }
    }

    var canGoBack: Bool { (position ?? history.count) > 0 }

    func start() async {
        if let next = await library.run({ try $0.nextCard(scope: nil, now: .current) }) {
            live = next
        }
    }

    /// Grades the shown card and moves on: to the next answered card when going forward again
    /// after going back, else to the core's next card.
    func grade(_ answer: Answer) async {
        if let position {
            let entry = history[position]
            if entry.answer != answer {
                let stored = await library.run { collection in
                    try collection.regrade(slot: entry.slot, answer: answer, now: .current)
                    return try collection.nextCard(scope: nil, now: .current)
                }
                guard let stored else { return }
                history[position].answer = answer
                live = stored
            }
            self.position = position + 1 < history.count ? position + 1 : nil
        } else if let card = live {
            let stored = await library.run { collection in
                let slot = try collection.answer(card: card.id, answer: answer, now: .current)
                return (slot, try collection.nextCard(scope: nil, now: .current))
            }
            guard let (slot, next) = stored else { return }
            history.append(Answered(card: card, slot: slot, answer: answer))
            live = next
        }
    }

    func back() {
        guard canGoBack else { return }
        position = (position ?? history.count) - 1
    }
}
