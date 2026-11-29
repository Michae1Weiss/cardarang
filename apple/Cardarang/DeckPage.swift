// A deck: its study button, its sub-decks, then all of its cards as one long page, each edited
// in place (PRODUCT.md 4.2), with empty cards to fill at the bottom.

import SwiftUI

struct DeckPage: View {
    let library: Library
    let deckID: String
    @Binding var path: [Route]
    @State private var slots: [CardSlot] = []
    @State private var title = ""
    @State private var confirmingDelete = false
    @FocusState private var focus: CardField?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List {
            Section {
                StudyButton(counts: library.deckCounts[deckID]) { path.append(.study(deckID)) }
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            }

            Section("Decks") {
                DeckRows(library: library, parent: deckID)
            }

            Section {
                ForEach(slots) { slot in
                    CardEditor(slot: slot, focus: $focus)
                        .listRowInsets(EdgeInsets(top: 6, leading: 0, bottom: 6, trailing: 0))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                        .swipeActions {
                            if slot.card != nil {
                                Button("Delete", systemImage: "trash", role: .destructive) { delete(slot) }
                            }
                        }
                        .contextMenu {
                            if slot.card != nil {
                                Menu("Move to", systemImage: "folder") {
                                    ForEach(library.decks.filter { $0.id != deckID }, id: \.id) { target in
                                        Button(library.path(of: target)) { move(slot, to: target.id) }
                                    }
                                }
                                Button("Delete", systemImage: "trash", role: .destructive) { delete(slot) }
                            }
                        }
                }
                Button("Add 10 cards", systemImage: "plus") { addBlanks() }
            } header: {
                Text(cardsHeader)
            }
        }
        .navigationTitle($title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .toolbarTitleMenu {
            if let deck = library.deck(deckID) {
                DeckActions(library: library, deck: deck, rename: nil, delete: { confirmingDelete = true })
            }
        }
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Next") { focus = next(after: focus) }
            }
        }
        .onChange(of: title) { _, name in
            if let deck = library.deck(deckID), name != deck.name, !name.isEmpty {
                Task { await library.renameDeck(deckID, to: name) }
            }
        }
        .confirmationDialog(
            "Delete “\(library.deck(deckID)?.name ?? "")”?", isPresented: $confirmingDelete, titleVisibility: .visible
        ) {
            Button("Delete deck and its cards", role: .destructive) {
                Task {
                    await library.deleteDeck(deckID)
                    dismiss()
                }
            }
        } message: {
            Text("Its sub-decks and all their cards are deleted too.")
        }
        .task { await load() }
    }

    private var cardsHeader: String {
        let cards = slots.filter { $0.card != nil }
        let drafts = cards.filter(\.isDraft).count
        let count = cards.count == 1 ? "1 card" : "\(cards.count) cards"
        return drafts == 0 ? count : "\(count) · \(drafts) \(drafts == 1 ? "draft" : "drafts")"
    }

    private func load() async {
        title = library.deck(deckID)?.name ?? ""
        let id = deckID
        if let cards = await library.run({ try $0.cardsInDeck(deck: id) }) {
            slots = cards.map { CardSlot(card: $0, deck: id, library: library) }
        }
        if Debug.addBlanks { addBlanks() }
    }

    private func addBlanks() {
        let new = (0..<10).map { _ in CardSlot(card: nil, deck: deckID, library: library) }
        slots += new
        // The new rows exist only after this update; focusing one now would be ignored.
        Task { @MainActor in focus = .front(new[0].id) }
    }

    /// Front to back of the same card, back to the next card's front.
    private func next(after field: CardField?) -> CardField? {
        switch field {
        case let .front(id):
            return .back(id)
        case let .back(id):
            guard let index = slots.firstIndex(where: { $0.id == id }), index + 1 < slots.count else { return nil }
            return .front(slots[index + 1].id)
        case nil:
            return nil
        }
    }

    private func delete(_ slot: CardSlot) {
        guard let card = slot.card else { return }
        slots.removeAll { $0.id == slot.id }
        Task {
            _ = await library.run { try $0.deleteCard(id: card.id, now: .current) }
            await library.refresh()
        }
    }

    private func move(_ slot: CardSlot, to deck: String) {
        guard let card = slot.card else { return }
        slots.removeAll { $0.id == slot.id }
        Task {
            _ = await library.run { try $0.moveCard(id: card.id, deck: deck, now: .current) }
            await library.refresh()
        }
    }
}
