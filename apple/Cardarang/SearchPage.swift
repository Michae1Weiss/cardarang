// The Search tab: every card whose front or back contains what is typed, ignoring case and
// accents; a result opens its deck. Also answers "do I have this word already?".

import SwiftUI

struct SearchPage: View {
    let library: Library
    @State private var query = ""
    @State private var cards: [Card] = []

    var body: some View {
        List(results, id: \.id) { card in
            NavigationLink(value: Route.deck(card.deck)) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(MarkdownText.plain(card.front.text))
                        .font(.headline)
                    if !card.back.text.isEmpty {
                        Text(MarkdownText.plain(card.back.text))
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                    if let deck = library.deck(card.deck) {
                        Text(library.path(of: deck))
                            .font(.footnote)
                            .foregroundStyle(.tertiary)
                    }
                }
            }
        }
        .overlay {
            if !query.isEmpty && results.isEmpty {
                ContentUnavailableView.search(text: query)
            }
        }
        .navigationTitle("Search")
        .searchable(text: $query, prompt: "Words and phrases")
        .autocorrectionDisabled()
        .textInputAutocapitalization(.never)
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
