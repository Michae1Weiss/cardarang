// The pieces home and a deck page share: a row per deck with its menu (rename in place, move,
// delete), the row that creates a deck, and the study button with today's count.

import SwiftUI

/// The decks under `parent` (`nil` for the top level), then a row to create one there.
struct DeckRows: View {
    let library: Library
    let parent: String?

    var body: some View {
        ForEach(library.children(of: parent), id: \.id) { deck in
            DeckRow(library: library, deck: deck)
        }
        NewDeckRow(library: library, parent: parent)
    }
}

private struct DeckRow: View {
    let library: Library
    let deck: Deck
    @State private var renaming = false
    @State private var name = ""
    @State private var confirmingDelete = false
    @FocusState private var nameFocused: Bool

    var body: some View {
        Group {
            if renaming {
                TextField("Deck name", text: $name)
                    .autocorrectionDisabled()
                    .focused($nameFocused)
                    .submitLabel(.done)
                    .onAppear { nameFocused = true }
                    .onSubmit {
                        renaming = false
                        Task { await library.renameDeck(deck.id, to: name) }
                    }
            } else {
                NavigationLink(value: Route.deck(deck.id)) {
                    HStack {
                        Text(deck.name)
                        Spacer()
                        let due = library.deckCounts[deck.id].map { $0.due + $0.new } ?? 0
                        if due > 0 {
                            Text("\(due)").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .contextMenu {
            DeckActions(library: library, deck: deck, rename: {
                name = deck.name
                renaming = true
            }, delete: { confirmingDelete = true })
        }
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) { confirmingDelete = true }
        }
        .deleteConfirmation(deck, isPresented: $confirmingDelete) {
            Task { await library.deleteDeck(deck.id) }
        }
    }
}

/// Rename, move and delete, for a deck's context menu and its page's title menu.
struct DeckActions: View {
    let library: Library
    let deck: Deck
    /// `nil` offers the system rename of an editable navigation title instead.
    let rename: (() -> Void)?
    let delete: () -> Void

    var body: some View {
        if let rename {
            Button("Rename", systemImage: "pencil", action: rename)
        } else {
            RenameButton()
        }
        Menu("Move to", systemImage: "folder") {
            if deck.parent != nil {
                Button("Top level") { Task { await library.moveDeck(deck.id, under: nil) } }
            }
            ForEach(library.moveTargets(for: deck).filter { $0.id != deck.parent }, id: \.id) { target in
                Button(library.path(of: target)) { Task { await library.moveDeck(deck.id, under: target.id) } }
            }
        }
        Button("Delete", systemImage: "trash", role: .destructive, action: delete)
    }
}

extension View {
    /// Deleting a deck takes its sub-decks and cards with it, so it is confirmed first.
    func deleteConfirmation(_ deck: Deck, isPresented: Binding<Bool>, delete: @escaping () -> Void) -> some View {
        confirmationDialog("Delete “\(deck.name)”?", isPresented: isPresented, titleVisibility: .visible) {
            Button("Delete deck and its cards", role: .destructive, action: delete)
        } message: {
            Text("Its sub-decks and all their cards are deleted too.")
        }
    }
}

private struct NewDeckRow: View {
    let library: Library
    let parent: String?
    @State private var name = ""

    var body: some View {
        HStack {
            Image(systemName: "plus").foregroundStyle(.secondary)
            TextField(parent == nil ? "New deck" : "New sub-deck", text: $name)
                // Deck names are often German or English words that autocorrect would change.
                .autocorrectionDisabled()
                .submitLabel(.done)
                .onSubmit {
                    let typed = name
                    name = ""
                    Task { await library.createDeck(typed, parent: parent) }
                }
        }
    }
}

/// The main action (PRODUCT.md, principle 1) with today's count below it.
struct StudyButton: View {
    let counts: StudyCounts?
    let action: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            Button(action: action) {
                Text("Study")
                    .font(.title2.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)

            Text(summary)
                .foregroundStyle(.secondary)
        }
    }

    private var summary: String {
        // A space keeps the line's height while loading, so nothing moves (principle 2).
        guard let counts else { return " " }
        return switch counts.due + counts.new {
        case 0: "Nothing to study for now"
        case 1: "1 card for today"
        case let n: "\(n) cards for today"
        }
    }
}
