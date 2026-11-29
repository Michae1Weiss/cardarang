// One card on a deck page while it is edited: its text as typed, saved to the core shortly
// after typing stops. A blank slot becomes a card once its front has text.

import Foundation

@MainActor
@Observable
final class CardSlot: Identifiable {
    let id = UUID()
    /// The stored card; `nil` until the slot's front first has text.
    private(set) var card: Card?
    var front: String { didSet { scheduleSave() } }
    var back: String { didSet { scheduleSave() } }

    @ObservationIgnored private let library: Library
    @ObservationIgnored private let deck: String
    /// Saves run one after another, so a slot never creates its card twice.
    @ObservationIgnored private var lastSave: Task<Void, Never>?
    @ObservationIgnored private var edits = 0

    init(card: Card?, deck: String, library: Library) {
        self.card = card
        self.deck = deck
        self.library = library
        front = card?.front.text ?? ""
        back = card?.back.text ?? ""
    }

    /// A front without a back: kept, never studied (glossary: draft).
    var isDraft: Bool {
        guard let card else { return false }
        return back.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && card.back.media.isEmpty
    }

    private func scheduleSave() {
        edits += 1
        let edit = edits
        let previous = lastSave
        lastSave = Task {
            try? await Task.sleep(for: .milliseconds(400))
            await previous?.value
            // A later edit has its own save queued.
            guard edit == edits else { return }
            await store()
        }
    }

    private func store() async {
        let front = front
        let back = back
        if let card {
            let frontSide = Side(text: front, media: card.front.media)
            let backSide = Side(text: back, media: card.back.media)
            // The core refuses an empty front; deleting a card is its own action.
            guard !front.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !frontSide.media.isEmpty,
                  frontSide != card.front || backSide != card.back
            else { return }
            let id = card.id
            if let stored = await library.run({ collection in
                try collection.updateCard(id: id, front: frontSide, back: backSide, now: .current)
                return try collection.card(id: id)
            }) {
                self.card = stored
            }
        } else if !front.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let deck = deck
            self.card = await library.run { collection in
                let id = try collection.addCard(
                    deck: deck, front: Side(text: front, media: []), back: Side(text: back, media: []), now: .current)
                return try collection.card(id: id)
            }
        }
    }
}
