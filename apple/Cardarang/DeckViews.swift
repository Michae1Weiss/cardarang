// The pieces home and a deck page share: the study bar at the bottom, a row per deck with its
// menu (rename in place, move, delete), and the row a new deck's name is typed into.

import SwiftUI

/// The main action (PRODUCT.md, principle 1): a small button in the navigation bar, on home and
/// every deck page, with how many cards a session would show now. Absent when there are none.
struct StudyButton: View {
    let outlook: Outlook?
    let study: () -> Void

    var body: some View {
        if let count = outlook?.readyCount, count > 0 {
            Button(action: study) {
                // Not a Label: the navigation bar shows a Label's icon only, and the count is
                // the point.
                HStack(spacing: 5) {
                    Image(systemName: "play.fill").font(.caption)
                    Text("\(count)").monospacedDigit().fontWeight(.semibold)
                }
                .padding(.horizontal, 4)
            }
            .modifier(ProminentGlass())
            .accessibilityLabel(count == 1 ? "Study 1 card" : "Study \(count) cards")
        }
    }
}

/// Liquid Glass from iOS 26, the filled style before it.
private struct ProminentGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        }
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
                    // The height on the label, not around the row: around it, a swiped row slid
                    // its name out of the capsule iOS 26 shrinks it into.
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
                    .frame(minHeight: DeckRows.rowHeight)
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

/// Focused as it appears. Return, Done in the navigation bar or leaving the row creates the deck;
/// with no name typed, leaving cancels.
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
            .onSubmit(finish)
            .onChange(of: focused) { _, now in
                if !now { finish() }
            }
    }

    private func finish() {
        guard creating else { return }
        creating = false
        let typed = name
        Task { await library.createDeck(typed, parent: parent) }
    }
}

/// Ends typing anywhere: what a Done button does in the navigation bar.
@MainActor
func endEditing() {
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
}
