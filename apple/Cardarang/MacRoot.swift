// The Mac window, laid out as Reminders and Notes on the Mac: a sidebar with Study, Progress,
// every deck with what it has ready, and Recently Deleted; the chosen one on the right, with its
// own navigation for sessions and a measure's page. Search sits in the sidebar's toolbar and
// shows matching cards on the right. The pages are the iPhone's (ADR 0012).

#if os(macOS)
import SwiftUI

/// What the sidebar shows on the right.
enum SidebarItem: Hashable {
    case study, progress, trash
    case deck(String)
}

struct MacRoot: View {
    let library: Library
    @State private var selection: SidebarItem? = Debug.openSidebar
    @State private var path: [Route] = []
    /// The card a search result opens its deck at.
    @State private var foundCard: String?
    @State private var query = ""
    @State private var cards: [Card] = []
    @State private var naming: DeckNaming?
    @State private var deleting: Deck?
    @State private var styling: String?
    @State private var creatingDeck = false

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            NavigationStack(path: $path) {
                detail
                    .navigationDestination(for: Route.self) {
                        RouteDestination(route: $0, library: library, path: $path)
                    }
            }
        }
        .searchable(text: $query, placement: .sidebar, prompt: "Search Cards")
        .onChange(of: query) { _, text in
            // Loaded as a search starts, so it has the cards written since the last one.
            if text.isEmpty { cards = [] } else if cards.isEmpty { Task { await loadCards() } }
        }
        .onChange(of: selection) {
            path = []
            if case .deck = selection {} else { foundCard = nil }
        }
        .alert(naming?.title ?? "", isPresented: Binding(get: { naming != nil }, set: { if !$0 { naming = nil } })) {
            TextField("Deck name", text: Binding(get: { naming?.name ?? "" }, set: { naming?.name = $0 }))
            Button("Cancel", role: .cancel) { naming = nil }
            Button(naming?.deck == nil ? "Create" : "Rename") { finishNaming() }
        }
        .confirmationDialog("Delete “\(deleting?.name ?? "")”?",
                            isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible) {
            Button("Delete deck and its cards", role: .destructive) {
                guard let deck = deleting else { return }
                if selection == .deck(deck.id) { selection = .study }
                Task { await library.deleteDeck(deck.id) }
            }
        } message: {
            Text("All its cards are deleted too.")
        }
        .sheet(item: Binding(get: { styling.map(StyledDeck.init) }, set: { styling = $0?.id })) { item in
            DeckStyleSheet(library: library, deckID: item.id)
        }
        .sheet(isPresented: $creatingDeck) {
            NewDeckSheet(library: library) { id in selection = .deck(id) }
        }
        .onAppear { Task { await library.refresh() } }
        .task(id: library.decks.count) {
            // CARDARANG_OPEN=deck:<name> once the decks are known.
            if let name = Debug.openDeck, case .study? = selection,
               let deck = library.decks.first(where: { $0.name == name }) {
                selection = .deck(deck.id)
            }
        }
    }

    private var sidebar: some View {
        List(selection: $selection) {
            Section {
                studyLabel
                    .tag(SidebarItem.study)
                Label("Progress", systemImage: "chart.bar.xaxis")
                    .tag(SidebarItem.progress)
            }
            Section("Decks") {
                ForEach(library.decks, id: \.id) { deck in
                    Label {
                        Text(deck.name)
                    } icon: {
                        DeckIcon(deck: deck, size: 20)
                    }
                    .badge(library.deckOutlooks[deck.id]?.readyCount ?? 0)
                        .tag(SidebarItem.deck(deck.id))
                        .contextMenu {
                            Button("Rename…", systemImage: "pencil") {
                                naming = DeckNaming(deck: deck.id, name: deck.name)
                            }
                            Button("Colour and Symbol…", systemImage: "paintpalette") { styling = deck.id }
                            Button("Delete…", systemImage: "trash", role: .destructive) { deleting = deck }
                        }
                }
            }
            Section {
                Label("Recently Deleted", systemImage: "trash")
                    .badge(library.deletedCount)
                    .tag(SidebarItem.trash)
            }
        }
        .navigationSplitViewColumnWidth(min: 200, ideal: 230)
        .toolbar {
            ToolbarItem {
                Button("New Deck", systemImage: "plus") { creatingDeck = true }
                    .keyboardShortcut("n", modifiers: [.command, .shift])
                    .help("New Deck (⇧⌘N)")
            }
        }
    }

    /// Study while there is something to study; once every card is done, says so.
    @ViewBuilder
    private var studyLabel: some View {
        let ready = library.outlook?.readyCount ?? 0
        // Nothing to be done with before there is a deck.
        if ready > 0 || library.outlook == nil || library.decks.isEmpty {
            Label("Study", systemImage: "play.fill")
                .badge(ready)
        } else {
            Label {
                Text("All Done")
            } icon: {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
            }
        }
    }

    /// The page under the window's toolbar too, as in Notes: a bar of its own over a grey page
    /// cut the window in two.
    private var detail: some View {
        detailPage
            .toolbarBackgroundVisibility(.hidden, for: .windowToolbar)
    }

    @ViewBuilder
    private var detailPage: some View {
        if !query.trimmingCharacters(in: .whitespaces).isEmpty {
            let results = SearchResults.matches(query, in: cards)
            List {
                SearchResults(library: library, results: results) { card in
                    foundCard = card.id
                    selection = .deck(card.deck)
                    query = ""
                }
            }
            .overlay {
                if results.isEmpty { ContentUnavailableView.search(text: query) }
            }
            .navigationTitle("Search")
        } else {
            switch selection {
            case .study, nil:
                StudyView(library: library, scope: nil)
                    .navigationTitle((library.outlook?.readyCount ?? 1) > 0 || library.decks.isEmpty ? "Study" : "All Done")
            case .progress:
                ProgressPage(library: library)
            case .trash:
                TrashPage(library: library)
            case let .deck(id):
                DeckPage(library: library, deckID: id, card: foundCard, path: $path)
                    .id("\(id)/\(foundCard ?? "")")
            }
        }
    }

    private func finishNaming() {
        guard let naming else { return }
        self.naming = nil
        Task {
            if let id = naming.deck {
                await library.renameDeck(id, to: naming.name)
            } else if let id = await library.createDeck(naming.name) {
                selection = .deck(id)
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

/// The deck whose colour and symbol the sheet shows.
private struct StyledDeck: Identifiable {
    let id: String
}

/// A deck being named in the alert: `deck` is `nil` for a new one.
private struct DeckNaming {
    let deck: String?
    var name: String

    var title: String { deck == nil ? "New Deck" : "Rename Deck" }
}
#endif
