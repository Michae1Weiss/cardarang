// A deck: all of its cards as one long page, each edited in place (PRODUCT.md 4.2), and always
// one empty card at the end for the next. The study button in the navigation bar studies it.

import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct DeckPage: View {
    let library: Library
    let deckID: String
    /// The card to scroll to as the page opens, from search.
    let card: String?
    @Binding var path: [Route]
    /// The deck's cards, then exactly one empty slot.
    @State private var slots: [CardSlot] = []
    @State private var title = ""
    @State private var confirmingDelete = false
    @State private var styling = false
    /// The slot of `card`, marked for a moment once the page has scrolled to it.
    @State private var found: UUID?
    /// The card deleted last, while Undo is offered for it.
    @State private var deleted: Deleted?
    @State private var focus: CardField?
    /// The picture selected for resizing or cropping; writing ends it.
    @State private var picked: PickedPicture?
    /// The side a medium being picked goes to: the picker takes the focus away.
    @State private var mediaTarget: CardField?
    @State private var pickingPhoto = false
    @State private var photo: PhotosPickerItem?
    @State private var pickingFile = false
    @Environment(\.dismiss) private var dismiss

    init(library: Library, deckID: String, card: String? = nil, path: Binding<[Route]>) {
        self.library = library
        self.deckID = deckID
        self.card = card
        _path = path
        // Known before the page appears, so the title slides in with it instead of after.
        _title = State(initialValue: library.deck(deckID)?.name ?? "")
    }

    var body: some View {
        ScrollViewReader { scroller in
            cardsList
            .scrollDismissesKeyboard(.interactively)
            #if os(macOS)
            .onExitCommand {
                focus = nil
                picked = nil
            }
            #endif
            // From search: to the card, outlined until it has been seen.
            .onChange(of: slots.count) { before, _ in
                guard before == 0, let card, let slot = slots.first(where: { $0.card?.id == card }) else { return }
                Task {
                    // Twice: the list knows the heights of cards above only once it has laid
                    // them out on the way down, so the first jump falls short.
                    try? await Task.sleep(for: .milliseconds(100))
                    scroller.scrollTo(slot.id, anchor: .top)
                    try? await Task.sleep(for: .milliseconds(150))
                    scroller.scrollTo(slot.id, anchor: .top)
                    withAnimation(.easeIn(duration: 0.2)) { found = slot.id }
                    try? await Task.sleep(for: .seconds(1.6))
                    withAnimation(.easeOut(duration: 0.6)) { found = nil }
                }
            }
            // For screenshots of a side being edited, without a click.
            .onChange(of: slots.count) { before, _ in
                guard before == 0, let front = Debug.edit,
                      let slot = slots.first(where: { $0.front.texts.first == front }) else { return }
                if let id = slot.back.pictures.first?.id { slot.text(front: false).onFocus = .picture(id) }
                focus = .back(slot.id)
            }
            // The card being written to the top, once the keyboard is up and the list knows its
            // new height: text runs top down, so front and back start there, above the keyboard.
            .onChange(of: focus) { _, field in
                guard let field else { return }
                let id = field.slot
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
                    #if os(iOS)
                    // While writing, the same place ends it, as in Notes.
                    if focus != nil || picked != nil {
                        Button("Done", systemImage: "checkmark") {
                            focus = nil
                            picked = nil
                            endEditing()
                        }
                    } else {
                        newCard(scroller)
                    }
                    #else
                    // A Mac ends writing with a click beside the cards or Escape, so + stays.
                    newCard(scroller)
                    #endif
                }
            }
        }
        // Below the list, not over it: over it, taps went to the card underneath.
        .safeAreaInset(edge: .bottom) {
            if focus != nil {
                // Ours, not the keyboard toolbar: that one sits on the keys with no gap.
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
        .inlineTitle()
        .toolbarRole(.editor)
        .toolbarTitleMenu {
            if let deck = library.deck(deckID) {
                DeckActions(library: library, deck: deck, rename: nil, style: { styling = true },
                            delete: { confirmingDelete = true })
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
        .sheet(isPresented: $styling) {
            DeckStyleSheet(library: library, deckID: deckID)
                .presentationDetents([.medium, .large])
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
            Text("All its cards are deleted too.")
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

    /// The cards, a List on the iPhone. On the Mac a plain column: a List there frames the whole
    /// row while a card's menu is open, not the card.
    @ViewBuilder
    private var cardsList: some View {
        #if os(macOS)
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                Text(cardsHeader)
                    .font(.subheadline.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .readableWidth()
                ForEach(slots) { slot in
                    cardRow(slot)
                }
            }
            .padding(20)
            // A click beside or between the cards ends writing, as in Notes; one on a card is
            // the card's, which places the cursor.
            .contentShape(.rect)
            .onTapGesture {
                focus = nil
                picked = nil
            }
        }
        .background(Color.groupedBackground)
        #else
        List {
            Section {
                ForEach(slots) { slot in
                    cardRow(slot)
                        .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
                        .listRowBackground(Color.clear)
                        .listRowSeparator(.hidden)
                }
            } header: {
                Text(cardsHeader)
            }
        }
        #endif
    }

    private func cardRow(_ slot: CardSlot) -> some View {
        CardEditor(slot: slot, focus: $focus, picked: $picked)
            .overlay {
                RoundedRectangle(cornerRadius: 28, style: .continuous)
                    .strokeBorder(.tint, lineWidth: 3)
                    .opacity(found == slot.id ? 1 : 0)
            }
            // No swipe to delete: in a session a swipe grades a card, so here the
            // same gesture would mean something else; deleting is in the menu.
            .contextMenu {
                // While the card is edited a long press selects text or lifts a picture.
                if slot.card != nil, focus?.slot != slot.id {
                    // Only with somewhere to move to.
                    let others = library.decks.filter { $0.id != deckID }
                    if !others.isEmpty {
                        Menu("Move to", systemImage: "folder") {
                            ForEach(others, id: \.id) { target in
                                Button(target.name) { move(slot, to: target.id) }
                            }
                        }
                    }
                    Button("Delete", systemImage: "trash", role: .destructive) { delete(slot) }
                }
            }
            // After the menu, so the menu belongs to the card and not to the width around it.
            .readableWidth()
            #if os(macOS)
            .contentShape(.rect)
            .onTapGesture {
                focus = nil
                picked = nil
            }
            #endif
            .id(slot.id)
    }

    private func newCard(_ scroller: ScrollViewProxy) -> some View {
        Button("New card", systemImage: "plus") {
            guard let blank = slots.last else { return }
            withAnimation { scroller.scrollTo(blank.id, anchor: .center) }
            focus = .front(blank.id)
        }
        .keyboardShortcut("n")
        .help("New Card (⌘N)")
    }

    private func slot(for field: CardField?) -> (CardSlot, front: Bool)? {
        guard let field else { return nil }
        return slots.first { $0.id == field.slot }.map { ($0, field.isFront) }
    }

    /// Formats the text being typed in.
    private func format(_ style: Formatting) {
        guard let (slot, front) = slot(for: focus) else { return }
        slot.text(front: front).editor?.format(style)
    }

    /// Puts the picked medium where the cursor was and gives the side its focus back.
    private func attach(_ data: Data) async {
        guard let target = mediaTarget, let (slot, front) = slot(for: target),
              let id = await library.addMedia(data) else { return }
        if let editor = slot.text(front: front).editor {
            editor.insertPicture(id)
        } else if front {
            slot.front.append(id)
        } else {
            slot.back.append(id)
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
