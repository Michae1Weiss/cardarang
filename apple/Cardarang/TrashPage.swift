// Recently Deleted, after the page of the same name in Notes and Photos: the cards deleted in the
// last 30 days, shown as small cards rather than rows, each restored by its button or menu, or
// all at once. Deleted cards stay in the collection as tombstones for sync; this page only shows
// them.

import SwiftUI

struct TrashPage: View {
    let library: Library
    @State private var cards: [Card] = []
    @State private var loaded = false

    /// How far back the page reaches; older deletions are kept but not offered.
    nonisolated static let days = 30

    var body: some View {
        ScrollView {
            // Always some content: an empty scroll view shrank to nothing, taking the page's
            // colour and its "No Deleted Cards" with it.
            Color.clear.frame(height: 0)
            if !cards.isEmpty {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 160, maximum: 260), spacing: 12)], spacing: 12) {
                    ForEach(cards, id: \.id) { card in
                        DeletedCard(card: card, deck: library.deck(card.deck)?.name) { restore([card.id]) }
                            .contextMenu {
                                Button("Restore", systemImage: "arrow.uturn.backward") { restore([card.id]) }
                            }
                            .transition(.scale.combined(with: .opacity))
                    }
                }
                .padding(16)
                Text("Cards are listed here for \(Self.days) days.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.bottom, 24)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color.groupedBackground)
        .overlay {
            if loaded && cards.isEmpty {
                ContentUnavailableView("No Deleted Cards", systemImage: "trash",
                                       description: Text("Cards are listed here for \(Self.days) days."))
            }
        }
        .navigationTitle("Recently Deleted")
        .inlineTitle()
        .toolbar {
            if !cards.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button("Restore All") { restore(Set(cards.map(\.id))) }
                        .help("Put every card back in its deck")
                }
            }
        }
        .task { await load() }
    }

    private func load() async {
        let since = Now.current.ms - Int64(Self.days) * 86_400_000
        if let deleted = await library.run({ try $0.deletedCards(sinceMs: since) }) {
            cards = deleted
        }
        loaded = true
    }

    private func restore(_ ids: Set<String>) {
        withAnimation(.snappy) {
            cards.removeAll { ids.contains($0.id) }
        }
        Task {
            _ = await library.run { collection in
                for id in ids {
                    try collection.restoreCard(id: id, now: .current)
                }
            }
            await library.refresh()
        }
    }
}

/// A deleted card as a small card: front, back and deck, with a button that puts it back.
private struct DeletedCard: View {
    let card: Card
    let deck: String?
    let restore: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(MarkdownText.plain(card.front.text))
                .font(.headline)
                .lineLimit(2)
            Divider()
            let back = MarkdownText.plain(card.back.text)
            Text(back.isEmpty ? "Draft" : back)
                .font(.subheadline)
                .foregroundStyle(back.isEmpty ? .tertiary : .secondary)
                .lineLimit(4)
            Spacer(minLength: 0)
            HStack {
                if let deck {
                    Text(deck)
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                        .lineLimit(1)
                }
                Spacer()
                Button("Restore", systemImage: "arrow.uturn.backward", action: restore)
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .help("Restore to \(deck ?? "its deck")")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, minHeight: 150, alignment: .topLeading)
        .background(Color.groupedSurface, in: .rect(cornerRadius: 18, style: .continuous))
        .contentShape(.rect(cornerRadius: 18, style: .continuous))
    }
}
