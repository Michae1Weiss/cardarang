// Search, opened from the top of home: every card whose front or back contains what is typed,
// ignoring case and accents; a result opens its deck at that card. Also answers "do I have this
// word already?". The field is ready to type in as the page opens; closing it leaves the page.

import SwiftUI

struct SearchPage: View {
    let library: Library
    @State private var query = ""
    @State private var searching = false
    /// The field is opened once; back from a result, the results stay without the keyboard.
    @State private var opened = false
    @State private var cards: [Card] = []
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        List(results, id: \.id) { card in
            NavigationLink(value: Route.deck(card.deck, card: card.id)) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(MarkdownText.plain(card.front.text))
                        .font(.headline)
                    if !card.back.text.isEmpty {
                        Text(MarkdownText.plain(card.back.text))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    if let deck = library.deck(card.deck) {
                        Text(deck.name)
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                    }
                }
                .padding(.vertical, 2)
            }
        }
        .overlay {
            if query.trimmingCharacters(in: .whitespaces).isEmpty {
                ContentUnavailableView("Search Your Cards", systemImage: "magnifyingglass",
                                       description: Text("Fronts and backs in every deck."))
            } else if results.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        // Grey with or without results; an empty list would be white.
        .scrollContentBackground(.hidden)
        .background(Color(.systemGroupedBackground))
        .navigationTitle("Search")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .searchable(text: $query, isPresented: $searching, prompt: "Words and phrases")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
        .onAppear {
            if !opened {
                opened = true
                searching = true
            }
        }
        // Closing the field ends the search, as in Mail; the results stay while one is open.
        .onChange(of: searching) { _, now in
            if !now && query.isEmpty { dismiss() }
        }
        .task { await load() }
    }

    private var results: [Card] {
        let words = query.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return [] }
        return cards.filter { card in
            [card.front.text, card.back.text].contains {
                $0.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }

    private func load() async {
        let decks = library.decks.map(\.id)
        if let all = await library.run({ collection in
            try decks.flatMap { try collection.cardsInDeck(deck: $0) }
        }) {
            cards = all
        }
    }
}
