// Recently Deleted: cards deleted in the last 30 days, each with its deck, restored with a tap.
// Deleted cards stay in the collection as tombstones for sync; this page only shows them.

import SwiftUI

struct TrashPage: View {
    let library: Library
    @State private var cards: [Card] = []
    @State private var loaded = false

    /// How far back the page reaches; older deletions are kept but not offered.
    static let days = 30

    var body: some View {
        List {
            Section {
                ForEach(cards, id: \.id) { card in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        VStack(alignment: .leading, spacing: 4) {
                            Text(MarkdownText.plain(card.front.text))
                                .font(.headline)
                            if !card.back.text.isEmpty {
                                Text(MarkdownText.plain(card.back.text))
                                    .foregroundStyle(.secondary)
                                    .lineLimit(2)
                            }
                            if let deck = library.deck(card.deck) {
                                Label(library.path(of: deck), systemImage: "rectangle.stack")
                                    .font(.footnote)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Restore") { restore(card) }
                            .buttonStyle(.bordered)
                            .buttonBorderShape(.capsule)
                    }
                    .padding(.vertical, 4)
                }
            } footer: {
                if !cards.isEmpty {
                    Text("Deleted cards are listed here for \(Self.days) days.")
                }
            }
        }
        .overlay {
            if loaded && cards.isEmpty {
                ContentUnavailableView("No deleted cards", systemImage: "trash",
                                       description: Text("Cards you delete are listed here for \(Self.days) days."))
            }
        }
        .navigationTitle("Recently Deleted")
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
    }

    private func load() async {
        let since = Now.current.ms - Int64(Self.days) * 86_400_000
        if let deleted = await library.run({ try $0.deletedCards(sinceMs: since) }) {
            cards = deleted
        }
        loaded = true
    }

    private func restore(_ card: Card) {
        withAnimation { cards.removeAll { $0.id == card.id } }
        Task {
            _ = await library.run { try $0.restoreCard(id: card.id, now: .current) }
            await library.refresh()
        }
    }
}
