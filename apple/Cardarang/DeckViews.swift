// The pieces home and a deck page share: the study bar at the bottom, a row per deck with its
// menu (rename in place, move, delete), and the row a new deck's name is typed into.

import SwiftUI

/// The main action (PRODUCT.md, principle 1), first on home and on every deck page: how many
/// cards a session would show now, with the study button; when there are none, when more come.
struct TodayCard: View {
    let outlook: Outlook?
    let study: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Today")
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(.secondary)
            if let outlook, outlook.readyCount > 0 {
                Text(outlook.readyCount == 1 ? "1 card" : "\(outlook.readyCount) cards")
                    .font(.largeTitle.bold())
                Text(breakdown(outlook.ready))
                    .foregroundStyle(.secondary)
                Button(action: study) {
                    Label("Study", systemImage: "play.fill")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                }
                .buttonStyle(.borderedProminent)
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .padding(.top, 10)
            } else {
                // Nothing to press when there is nothing to study.
                Text(outlook == nil ? " " : "All done for now")
                    .font(.largeTitle.bold())
                Text(later)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 26, style: .continuous))
    }

    private func breakdown(_ ready: StudyCounts) -> String {
        [ready.due > 0 ? "\(ready.due) to review" : nil, ready.new > 0 ? "\(ready.new) new" : nil]
            .compactMap { $0 }
            .joined(separator: " · ")
    }

    private var later: String {
        switch outlook?.laterToday ?? 0 {
        case 0: "Nothing more today"
        case 1: "1 more later today"
        case let n: "\(n) more later today"
        }
    }
}

extension View {
    /// A section row that shows only its content, edge to edge within the list's margins.
    func bareRow() -> some View {
        listRowInsets(EdgeInsets(top: 0, leading: 0, bottom: 0, trailing: 0))
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
    }
}

/// The decks under `parent` (`nil` for the top level); while `creating`, first a row to name a
/// new one there.
struct DeckRows: View {
    /// One height for every row, so a row being named is as tall as one with a sub-deck count.
    static let rowHeight: CGFloat = 40

    let library: Library
    let parent: String?
    @Binding var creating: Bool

    var body: some View {
        if creating {
            NewDeckRow(library: library, parent: parent, creating: $creating)
                .frame(minHeight: DeckRows.rowHeight)
        }
        ForEach(library.children(of: parent), id: \.id) { deck in
            DeckRow(library: library, deck: deck)
                .frame(minHeight: DeckRows.rowHeight)
        }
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
                        VStack(alignment: .leading, spacing: 2) {
                            Text(deck.name)
                            let subDecks = library.children(of: deck.id).count
                            if subDecks > 0 {
                                Text(subDecks == 1 ? "1 deck" : "\(subDecks) decks")
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        let due = library.deckOutlooks[deck.id]?.readyCount ?? 0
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

/// Focused as it appears; Return creates the deck, an empty name or leaving the row cancels.
private struct NewDeckRow: View {
    let library: Library
    let parent: String?
    @Binding var creating: Bool
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(parent == nil ? "Deck name" : "Sub-deck name", text: $name)
            // Deck names are often German or English words that autocorrect would change.
            .autocorrectionDisabled()
            .submitLabel(.done)
            .focused($focused)
            .onAppear { focused = true }
            .onSubmit {
                creating = false
                let typed = name
                Task { await library.createDeck(typed, parent: parent) }
            }
            .onChange(of: focused) { _, now in
                if !now && name.trimmingCharacters(in: .whitespaces).isEmpty { creating = false }
            }
    }
}
