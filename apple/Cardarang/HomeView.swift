// Home, laid out as Reminders: every deck under a title in the bar's row, search and Progress
// grouped at the top with + beside them, and the main action, studying every deck, as the blue
// button in the bottom corner with how many cards it would show (PRODUCT.md, principle 1).
// Searching shows matching cards in place of the decks, its field on the keyboard, the bar's
// buttons hidden meanwhile.

import SwiftUI

struct HomeView: View {
    let library: Library
    @Binding var path: [Route]
    @State private var creating = false
    @State private var query = ""
    @State private var searching = false
    @FocusState private var searchFocused: Bool
    /// Every card, loaded when a search starts.
    @State private var cards: [Card] = []

    var body: some View {
        let typed = !query.trimmingCharacters(in: .whitespaces).isEmpty
        let results = SearchResults.matches(query, in: cards)
        List {
            if let failure = library.failure {
                Text(failure).foregroundStyle(.red)
            }
            if typed {
                SearchResults(library: library, results: results) { card in
                    searchFocused = false
                    path.append(.deck(card.deck, card: card.id))
                }
            } else if creating || !library.decks.isEmpty {
                Section {
                    DeckRows(library: library, creating: $creating)
                }
            }
        }
        .overlay {
            if typed && results.isEmpty {
                ContentUnavailableView.search(text: query)
            } else if !typed && library.decks.isEmpty && !creating && library.outlook != nil {
                ContentUnavailableView("No Decks", systemImage: "rectangle.stack",
                                       description: Text("Create a deck with +."))
            }
        }
        .scrollDismissesKeyboard(.interactively)
        // Grey with or without rows; a list without any is white.
        .scrollContentBackground(.hidden)
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Decks")
        // Large, yet in the row of the buttons, as Photos and Reminders: no line of its own.
        .toolbarTitleDisplayMode(.inlineLarge)
        .safeAreaInset(edge: .bottom) {
            if searching {
                SearchBar(query: $query, focused: $searchFocused) {
                    searchFocused = false
                    withAnimation(.snappy) {
                        searching = false
                        query = ""
                    }
                }
                .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .toolbar(searching ? .hidden : .automatic, for: .navigationBar)
        // The study button's bar too: hidden, not just empty, or it kept its height under the
        // search bar, which floated above it whenever the keyboard was down.
        .toolbar(searching ? .hidden : .automatic, for: .bottomBar)
        .toolbar {
            HomeToolbar(library: library, path: $path, creating: $creating, searching: searching) {
                withAnimation(.snappy) { searching = true }
                Task {
                    // Once the bar is there to take it.
                    try? await Task.sleep(for: .milliseconds(50))
                    searchFocused = true
                }
            }
        }
        .onChange(of: searching) { _, now in
            if now { Task { await loadCards() } }
        }
        .onAppear {
            Task { await library.refresh() }
            // Back from a result into a search still open: the keyboard again, as in Photos.
            if searching {
                Task {
                    try? await Task.sleep(for: .milliseconds(300))
                    searchFocused = true
                }
            }
        }
    }

    private func loadCards() async {
        let decks = library.decks.map(\.id)
        if let all = await library.run({ collection in
            try decks.flatMap { try collection.cardsInDeck(deck: $0) }
        }) {
            cards = all
        }
    }
}

private struct HomeToolbar: ToolbarContent {
    let library: Library
    @Binding var path: [Route]
    @Binding var creating: Bool
    let searching: Bool
    let search: () -> Void

    var body: some ToolbarContent {
        if #available(iOS 26.0, *) {
            // Search and Progress share a capsule, + has its own, as Reminders groups its bar.
            ToolbarItem(placement: .topBarTrailing) { searchButton }
            ToolbarItem(placement: .topBarTrailing) { progress }
            ToolbarSpacer(.fixed, placement: .topBarTrailing)
            ToolbarItem(placement: .topBarTrailing) { newDeck }
            ToolbarSpacer(.flexible, placement: .bottomBar)
            ToolbarItem(placement: .bottomBar) { study }
        } else {
            ToolbarItem(placement: .primaryAction) { searchButton }
            ToolbarItem(placement: .primaryAction) { progress }
            ToolbarItem(placement: .primaryAction) { newDeck }
            ToolbarItem(placement: .bottomBar) { study }
        }
    }

    private var searchButton: some View {
        Button("Search", systemImage: "magnifyingglass", action: search)
    }

    private var progress: some View {
        Button("Progress", systemImage: "chart.bar.xaxis") { path.append(.progress) }
    }

    @ViewBuilder
    private var newDeck: some View {
        // While a deck is named, the same place ends it, as in Notes.
        if creating {
            Button("Done", systemImage: "checkmark") { endEditing() }
        } else {
            Button("New Deck", systemImage: "plus") { creating = true }
        }
    }

    /// In the tint, with how many cards a session would show; absent when there are none.
    @ViewBuilder
    private var study: some View {
        let count = library.outlook?.readyCount ?? 0
        if count > 0 && !searching && !creating {
            Button {
                path.append(.study(nil))
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: "play.fill")
                    Text("\(count)").monospacedDigit()
                }
                .font(.title3.weight(.semibold))
                .padding(.horizontal, 6)
            }
            .modifier(ProminentGlass())
            .accessibilityLabel(count == 1 ? "Study 1 card" : "Study \(count) cards")
        }
    }
}
