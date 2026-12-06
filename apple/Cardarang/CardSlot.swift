// One card on a deck page while it is edited: its text as typed and its media, saved to the core
// shortly after typing stops. A blank slot becomes a card once its front has text or a medium.

import SwiftUI

@MainActor
@Observable
final class CardSlot: Identifiable {
    let id = UUID()
    /// The stored card; `nil` until the slot's front first has text.
    private(set) var card: Card?
    var front: String { didSet { scheduleSave() } }
    var back: String { didSet { scheduleSave() } }
    var frontMedia: [String] { didSet { scheduleSave() } }
    var backMedia: [String] { didSet { scheduleSave() } }
    /// Where the cursor is in each side, for formatting from the keyboard bar.
    var frontSelection: TextSelection?
    var backSelection: TextSelection?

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
        frontMedia = card?.front.media ?? []
        backMedia = card?.back.media ?? []
    }

    /// A front without a back: kept, never studied (glossary: draft).
    var isDraft: Bool {
        guard card != nil else { return false }
        return back.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && backMedia.isEmpty
    }

    /// Adds a picture or sound, dropped or pasted, after a side's other media.
    func attach(_ data: Data, front: Bool) async {
        guard let id = await library.addMedia(data) else { return }
        if front {
            frontMedia.append(id)
        } else {
            backMedia.append(id)
        }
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
        let frontSide = Side(text: front, media: frontMedia)
        let backSide = Side(text: back, media: backMedia)
        let hasFront = !front.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || !frontMedia.isEmpty
        if let card {
            // The core refuses an empty front; deleting a card is its own action.
            guard hasFront, frontSide != card.front || backSide != card.back
            else { return }
            let id = card.id
            if let stored = await library.run({ collection in
                try collection.updateCard(id: id, front: frontSide, back: backSide, now: .current)
                return try collection.card(id: id)
            }) {
                self.card = stored
                // A back written or removed changes what is ready to study.
                await library.refresh()
            }
        } else if hasFront {
            let deck = deck
            self.card = await library.run { collection in
                let id = try collection.addCard(deck: deck, front: frontSide, back: backSide, now: .current)
                return try collection.card(id: id)
            }
            await library.refresh()
        }
    }
}
