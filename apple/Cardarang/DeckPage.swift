// A deck: its sub-decks, then all of its cards as one long page, each edited in place
// (PRODUCT.md 4.2), and always one empty card at the end for the next. The study button in the
// navigation bar studies the deck with its sub-decks.

import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct DeckPage: View {
    let library: Library
    let deckID: String
    @Binding var path: [Route]
    /// The deck's cards, then exactly one empty slot.
    @State private var slots: [CardSlot] = []
    @State private var title = ""
    @State private var creatingDeck = false
    @State private var confirmingDelete = false
    /// The card deleted last, while Undo is offered for it.
    @State private var deleted: Deleted?
    @FocusState private var focus: CardField?
    /// The side a medium being picked goes to: the picker takes the focus away.
    @State private var mediaTarget: CardField?
    @State private var pickingPhoto = false
    @State private var photo: PhotosPickerItem?
    @State private var pickingFile = false
    @Environment(\.dismiss) private var dismiss

    init(library: Library, deckID: String, path: Binding<[Route]>) {
        self.library = library
        self.deckID = deckID
        _path = path
        // Known before the page appears, so the title slides in with it instead of after.
        _title = State(initialValue: library.deck(deckID)?.name ?? "")
    }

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
                            // No swipe to delete: in a session a swipe grades a card, so here the
                            // same gesture would mean something else; deleting is in the menu.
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
            .scrollDismissesKeyboard(.interactively)
            // The card being written to the top, once the keyboard is up and the list knows its
            // new height: text runs top down, so front and back start there, above the keyboard.
            .onChange(of: focus) { _, field in
                guard let field else { return }
                let id = switch field {
                case let .front(id), let .back(id): id
                }
                Task {
                    try? await Task.sleep(for: .milliseconds(350))
                    withAnimation { scroller.scrollTo(id, anchor: .top) }
                }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    // Kept while writing: the cards just added are ready to study.
                    StudyButton(outlook: library.deckOutlooks[deckID]) {
                        focus = nil
                        endEditing()
                        path.append(.study(deckID))
                    }
                }
                ToolbarItem(placement: .primaryAction) {
                    // While writing, the same place ends it, as in Notes.
                    if focus != nil || creatingDeck {
                        Button("Done", systemImage: "checkmark") {
                            focus = nil
                            endEditing()
                        }
                    } else {
                        Button("New card", systemImage: "plus") {
                            guard let blank = slots.last else { return }
                            withAnimation { scroller.scrollTo(blank.id, anchor: .center) }
                            focus = .front(blank.id)
                        }
                    }
                }
            }
        }
        // Below the list, not over it: over it, taps went to the card underneath.
        .safeAreaInset(edge: .bottom) {
            if focus != nil {
                // Ours, not the keyboard toolbar: that one sits tight on the keys; Notes leaves a gap.
                FormatBar(format: format, addPhoto: {
                    mediaTarget = focus
                    pickingPhoto = true
                }, addFile: {
                    mediaTarget = focus
                    pickingFile = true
                })
            } else if let deleted {
                UndoBanner(text: "Card deleted") { restore(deleted) }
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.snappy, value: deleted?.id)
        .navigationTitle($title)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarRole(.editor)
        .toolbarTitleMenu {
            if let deck = library.deck(deckID) {
                Button("New sub-deck", systemImage: "plus.rectangle.on.rectangle") { creatingDeck = true }
                DeckActions(library: library, deck: deck, rename: nil, delete: { confirmingDelete = true })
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
        .photosPicker(isPresented: $pickingPhoto, selection: $photo, matching: .any(of: [.images, .videos]))
        .onChange(of: photo) { _, item in
            guard let item else { return }
            photo = nil
            Task {
                if let data = try? await item.loadTransferable(type: Data.self) {
                    await attach(data)
                }
            }
        }
        .fileImporter(isPresented: $pickingFile, allowedContentTypes: [.image, .audio, .movie]) { result in
            guard case let .success(url) = result else { return }
            let scoped = url.startAccessingSecurityScopedResource()
            let data = try? Data(contentsOf: url)
            if scoped { url.stopAccessingSecurityScopedResource() }
            if let data { Task { await attach(data) } }
        }
        .task { await load() }
        .onAppear {
            // Where the next captured draft lands (issue #5).
            AppGroup.lastDeck = deckID
            Task { await library.refresh() }
        }
    }

    private func slot(for field: CardField?) -> (CardSlot, front: Bool)? {
        switch field {
        case let .front(id): slots.first { $0.id == id }.map { ($0, true) }
        case let .back(id): slots.first { $0.id == id }.map { ($0, false) }
        case nil: nil
        }
    }

    private func format(_ style: Formatting) {
        guard let (slot, front) = slot(for: focus) else { return }
        if front {
            style.apply(to: &slot.front, selection: &slot.frontSelection)
        } else {
            style.apply(to: &slot.back, selection: &slot.backSelection)
        }
    }

    /// Adds the picked medium after the side's other media and gives the side its focus back.
    private func attach(_ data: Data) async {
        guard let target = mediaTarget, let (slot, front) = slot(for: target),
              let id = await library.addMedia(data) else { return }
        if front {
            slot.frontMedia.append(id)
        } else {
            slot.backMedia.append(id)
        }
        focus = target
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
        let id = deckID
        if let cards = await library.run({ try $0.cardsInDeck(deck: id) }) {
            slots = cards.map { CardSlot(card: $0, deck: id, library: library) } + [blank()]
        }
    }

    /// Deleted in the core at once; Undo, offered for a few seconds, restores it, and so does
    /// Recently Deleted for 30 days.
    private func delete(_ slot: CardSlot) {
        guard let card = slot.card, let index = slots.firstIndex(where: { $0.id == slot.id }) else { return }
        slots.remove(at: index)
        let offer = Deleted(slot: slot, index: index, card: card.id)
        deleted = offer
        Task {
            _ = await library.run { try $0.deleteCard(id: card.id, now: .current) }
            await library.refresh()
            try? await Task.sleep(for: .seconds(6))
            if deleted?.id == offer.id { deleted = nil }
        }
    }

    private func restore(_ offer: Deleted) {
        deleted = nil
        slots.insert(offer.slot, at: min(offer.index, slots.count - 1))
        Task {
            _ = await library.run { try $0.restoreCard(id: offer.card, now: .current) }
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

private struct Deleted {
    let id = UUID()
    let slot: CardSlot
    let index: Int
    let card: String
}

/// What was just done, with Undo, at the bottom edge.
struct UndoBanner: View {
    let text: String
    let undo: () -> Void

    var body: some View {
        HStack(spacing: 16) {
            Text(text)
            Button("Undo", action: undo)
                .fontWeight(.semibold)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .background(.regularMaterial, in: .capsule)
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
        .padding(.bottom, 12)
    }
}

/// Formatting and media for the side being written, floating above the keyboard.
private struct FormatBar: View {
    let format: (Formatting) -> Void
    let addPhoto: () -> Void
    let addFile: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            ForEach(Formatting.allCases, id: \.self) { style in
                Button(style.title, systemImage: style.systemImage) { format(style) }
                    .keyboardShortcut(style.key, modifiers: .command)
            }
            Spacer()
            Button("Add Photo", systemImage: "photo", action: addPhoto)
            Button("Add File", systemImage: "paperclip", action: addFile)
        }
        .labelStyle(.iconOnly)
        .buttonStyle(.borderless)
        .font(.title3)
        .padding(.horizontal, 18)
        .frame(height: 48)
        .modifier(BarBackground())
        .padding(.horizontal, 12)
        .padding(.bottom, 10)
    }
}

/// Liquid Glass from iOS 26, a material capsule before it.
private struct BarBackground: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.glassEffect(.regular, in: .capsule)
        } else {
            content.background(.regularMaterial, in: .capsule)
        }
    }
}
