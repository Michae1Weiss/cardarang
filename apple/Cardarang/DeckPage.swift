// A deck: its sub-decks, then all of its cards as one long page, each edited in place
// (PRODUCT.md 4.2), and always one empty card at the end for the next. The study bar studies
// the deck with its sub-decks.

import SwiftUI

struct DeckPage: View {
    let library: Library
    let deckID: String
    @Binding var path: [Route]
    /// The deck's cards, then exactly one empty slot.
    @State private var slots: [CardSlot] = []
    @State private var title = ""
    @State private var creatingDeck = false
    @State private var confirmingDelete = false
    @FocusState private var focus: CardField?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollViewReader { scroller in
            List {
                if creatingDeck || !library.children(of: deckID).isEmpty {
                    Section("Decks") {
                        DeckRows(library: library, parent: deckID, creating: $creatingDeck)
                    }
                }

                Section {
                    ForEach(slots) { slot in
                        CardEditor(slot: slot, focus: $focus)
                            .id(slot.id)
                            .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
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
                } header: {
                    Text(cardsHeader)
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("New card", systemImage: "plus") {
                        guard let blank = slots.last else { return }
                        withAnimation { scroller.scrollTo(blank.id, anchor: .center) }
                        focus = .front(blank.id)
                    }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Next") { focus = next(after: focus) }
                }
            }
        }
        .navigationTitle($title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .toolbarTitleMenu {
            if let deck = library.deck(deckID) {
                Button("New sub-deck", systemImage: "plus.rectangle.on.rectangle") { creatingDeck = true }
                DeckActions(library: library, deck: deck, rename: nil, delete: { confirmingDelete = true })
            }
        }
        .safeAreaInset(edge: .bottom) {
            // Out of the way while a card is written: above the keyboard it would cover it.
            if focus == nil && !creatingDeck {
                StudyBar(counts: library.deckCounts[deckID]) { path.append(.study(deckID)) }
            }
        }
        .onChange(of: title) { _, name in
            if let deck = library.deck(deckID), name != deck.name, !name.isEmpty {
                Task { await library.renameDeck(deckID, to: name) }
            }
        }
        // The empty card became a card: put a new empty one after it.
        .onChange(of: slots.last?.card?.id) { _, id in
            if id != nil { slots.append(blank()) }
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
        .onAppear { Task { await library.refresh() } }
    }

    private var cardsHeader: String {
        let cards = slots.filter { $0.card != nil }
        let drafts = cards.filter(\.isDraft).count
        let count = cards.count == 1 ? "1 card" : "\(cards.count) cards"
        return drafts == 0 ? count : "\(count) · \(drafts) \(drafts == 1 ? "draft" : "drafts")"
    }

    private func blank() -> CardSlot {
        CardSlot(card: nil, deck: deckID, library: library)
    }

    private func load() async {
        title = library.deck(deckID)?.name ?? ""
        let id = deckID
        if let cards = await library.run({ try $0.cardsInDeck(deck: id) }) {
            slots = cards.map { CardSlot(card: $0, deck: id, library: library) } + [blank()]
        }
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
