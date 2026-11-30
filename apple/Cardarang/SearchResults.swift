// Search results on home, as Reminders shows them in place of its lists: every card whose front
// or back contains what is typed, ignoring case and accents; a result opens its deck at that card.
// Also answers "do I have this word already?".

import SwiftUI

struct SearchResults: View {
    let library: Library
    let results: [Card]

    var body: some View {
        Section {
            ForEach(results, id: \.id) { card in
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
        } header: {
            if !results.isEmpty {
                Text(results.count == 1 ? "1 card" : "\(results.count) cards")
            }
        }
    }

    static func matches(_ query: String, in cards: [Card]) -> [Card] {
        let words = query.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return [] }
        return cards.filter { card in
            [card.front.text, card.back.text].contains {
                $0.range(of: words, options: [.caseInsensitive, .diacriticInsensitive]) != nil
            }
        }
    }
}
