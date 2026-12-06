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
            .keyboardShortcut(.return, modifiers: .command)
            .help(count == 1 ? "Study 1 card (⌘↩)" : "Study \(count) cards (⌘↩)")
            .accessibilityLabel(count == 1 ? "Study 1 card" : "Study \(count) cards")
        }
    }
}

/// Liquid Glass from iOS 26, the filled style before it.
struct ProminentGlass: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glassProminent)
        } else {
            content.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
        }
    }
}

/// Every deck, one level (PRODUCT.md 4.3); while `creating`, first a row to name a new one.
struct DeckRows: View {
    let library: Library
    @Binding var creating: Bool

    var body: some View {
        if creating {
            NewDeckRow(library: library, creating: $creating)
        }
        ForEach(library.decks, id: \.id) { deck in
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
    @State private var styling = false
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
                    // How many cards in words under the name; on the right only what is
                    // ready, in a pill of the tint, so the one number there means "to study".
                    let cards = library.deckCardCounts[deck.id] ?? 0
                    let ready = library.deckOutlooks[deck.id]?.readyCount ?? 0
                    HStack(spacing: 12) {
                        DeckIcon(deck: deck, size: 34)
                        VStack(alignment: .leading, spacing: 1) {
                            Text(deck.name)
                            Text(cards == 1 ? "1 card" : "\(cards) cards")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        Spacer()
                        if ready > 0 {
                            // White on the tint in a pill, round for one digit, as a badge.
                            // Proportional digits: a tabular "1" stood off the pill's middle.
                            Text("\(ready)")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 8)
                                .frame(minWidth: 26, minHeight: 26)
                                .background(Color.accentColor, in: .capsule)
                                .accessibilityLabel(ready == 1 ? "1 to study" : "\(ready) to study")
                        }
                    }
                }
            }
        }
        .contextMenu {
            DeckActions(library: library, deck: deck, rename: {
                name = deck.name
                renaming = true
            }, style: { styling = true }, delete: { confirmingDelete = true })
        }
        .swipeActions {
            Button("Delete", systemImage: "trash", role: .destructive) { confirmingDelete = true }
        }
        .sheet(isPresented: $styling) {
            DeckStyleSheet(library: library, deckID: deck.id)
                .presentationDetents([.medium, .large])
        }
        .deleteConfirmation(deck, isPresented: $confirmingDelete) {
            Task { await library.deleteDeck(deck.id) }
        }
    }
}

/// Rename and delete, for a deck's context menu and its page's title menu.
struct DeckActions: View {
    let library: Library
    let deck: Deck
    /// `nil` offers the system rename of an editable navigation title instead.
    let rename: (() -> Void)?
    let style: () -> Void
    let delete: () -> Void

    var body: some View {
        if let rename {
            Button("Rename", systemImage: "pencil", action: rename)
        } else {
            RenameButton()
        }
        Button("Colour and Symbol…", systemImage: "paintpalette", action: style)
        Button("Delete", systemImage: "trash", role: .destructive, action: delete)
    }
}

extension View {
    /// Deleting a deck takes its cards with it, so it is confirmed first.
    func deleteConfirmation(_ deck: Deck, isPresented: Binding<Bool>, delete: @escaping () -> Void) -> some View {
        confirmationDialog("Delete “\(deck.name)”?", isPresented: isPresented, titleVisibility: .visible) {
            Button("Delete deck and its cards", role: .destructive, action: delete)
        } message: {
            Text("All its cards are deleted too.")
        }
    }
}

/// Focused as it appears. Return, Done in the navigation bar or leaving the row creates the deck;
/// with no name typed, leaving cancels.
private struct NewDeckRow: View {
    let library: Library
    @Binding var creating: Bool
    @State private var name = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField("Deck name", text: $name)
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
        Task { await library.createDeck(typed) }
    }
}


