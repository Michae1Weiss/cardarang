// Recently Deleted, after the page of the same name in Notes and Photos: cards deleted in the
// last 30 days in a compact list, restored by a swipe, the context menu, or several at once
// under Select. Deleted cards stay in the collection as tombstones for sync; this page only
// shows them.

import SwiftUI

struct TrashPage: View {
    let library: Library
    @State private var cards: [Card] = []
    @State private var loaded = false
    @State private var selection: Set<String> = []
    #if os(iOS)
    @State private var editMode: EditMode = .inactive
    #endif

    /// How far back the page reaches; older deletions are kept but not offered.
    nonisolated static let days = 30

    var body: some View {
        List(selection: $selection) {
            Section {
                ForEach(cards, id: \.id) { card in
                    TrashRow(card: card, deck: library.deck(card.deck).map(library.path(of:)))
                        .swipeActions {
                            Button("Restore", systemImage: "arrow.uturn.backward") { restore([card.id]) }
                                .tint(.accentColor)
                        }
                        .contextMenu {
                            Button("Restore", systemImage: "arrow.uturn.backward") { restore([card.id]) }
                        }
                }
            } footer: {
                if !cards.isEmpty {
                    Text("Cards are listed here for \(Self.days) days.")
                }
            }
        }
        #if os(iOS)
        .environment(\.editMode, $editMode)
        #endif
        .overlay {
            if loaded && cards.isEmpty {
                ContentUnavailableView("No Deleted Cards", systemImage: "trash",
                                       description: Text("Cards are listed here for \(Self.days) days."))
            }
        }
        .navigationTitle("Recently Deleted")
        .inlineTitle()
        .toolbar {
            #if os(macOS)
            // On the Mac rows are picked with a click, Shift and Command, as in Finder.
            if !cards.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    if selection.isEmpty {
                        Button("Restore All") { restore(Set(cards.map(\.id))) }
                    } else {
                        Button("Restore \(selection.count)") { restore(selection) }
                    }
                }
            }
            #else
            if !cards.isEmpty {
                ToolbarItem(placement: .primaryAction) {
                    Button(editMode.isEditing ? "Done" : "Select") {
                        withAnimation {
                            editMode = editMode.isEditing ? .inactive : .active
                            selection = []
                        }
                    }
                    .fontWeight(editMode.isEditing ? .semibold : .regular)
                }
            }
            if editMode.isEditing {
                ToolbarItem(placement: .bottomBar) {
                    if selection.isEmpty {
                        Button("Restore All") { restore(Set(cards.map(\.id))) }
                    } else {
                        Button("Restore \(selection.count)") { restore(selection) }
                    }
                }
            }
            #endif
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
        withAnimation {
            cards.removeAll { ids.contains($0.id) }
            selection = []
            #if os(iOS)
            if cards.isEmpty { editMode = .inactive }
            #endif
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

/// The front as the title, the back and the deck as small lines under it, one line each.
private struct TrashRow: View {
    let card: Card
    let deck: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(MarkdownText.plain(card.front.text))
                .fontWeight(.semibold)
                .lineLimit(1)
            let back = MarkdownText.plain(card.back.text).replacingOccurrences(of: "\n", with: " ")
            Text(back.isEmpty ? "Draft" : back)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(1)
            if let deck {
                Text(deck)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .padding(.vertical, 1)
    }
}
