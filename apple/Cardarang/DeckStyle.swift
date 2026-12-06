// How a deck looks (ADR 0013), after Reminders' lists: a coloured circle with an emoji, such as a
// flag, or the name's first letter; and the sheet where both are picked. The core keeps the
// colour as a name and derives one for a deck that has none.

import SwiftUI

extension Deck {
    /// The core's colour name as the system colour of that name.
    var tint: Color {
        switch color {
        case "red": .red
        case "orange": .orange
        case "yellow": .yellow
        case "green": .green
        case "mint": .mint
        case "teal": .teal
        case "blue": .blue
        case "indigo": .indigo
        case "purple": .purple
        case "pink": .pink
        case "brown": .brown
        default: .gray
        }
    }
}

/// The deck's circle: its symbol, or the first letter of its name in white.
struct DeckIcon: View {
    let deck: Deck
    var size: CGFloat = 28

    var body: some View {
        Circle()
            .fill(deck.tint.gradient)
            .frame(width: size, height: size)
            .overlay {
                if deck.symbol.isEmpty {
                    Text(deck.name.prefix(1).uppercased())
                        .font(.system(size: size * 0.48, weight: .semibold, design: .rounded))
                        .foregroundStyle(.white)
                } else {
                    Text(deck.symbol)
                        .font(.system(size: size * 0.55))
                }
            }
            .accessibilityHidden(true)
    }
}

/// Colour and symbol of one deck, saved as they are tapped.
struct DeckStyleSheet: View {
    let library: Library
    let deckID: String
    @State private var symbol = ""
    @Environment(\.dismiss) private var dismiss

    /// Flags of the languages one learns most, then a few subjects; any other emoji can be typed.
    private static let suggestions = ["🇩🇪", "🇬🇧", "🇺🇸", "🇫🇷", "🇪🇸", "🇮🇹", "🇳🇱", "🇺🇦",
                                      "📚", "💬", "🧠", "⭐️", "🍎", "✈️", "💼", "🎵"]

    var body: some View {
        if let deck = library.deck(deckID) {
            NavigationStack {
                Form {
                    Section {
                        HStack {
                            Spacer()
                            VStack(spacing: 8) {
                                DeckIcon(deck: deck, size: 72)
                                Text(deck.name).font(.headline)
                            }
                            Spacer()
                        }
                        .listRowBackground(Color.clear)
                    }
                    Section("Colour") {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                            ForEach(deckColors(), id: \.self) { name in
                                let swatch = Deck(id: "", name: "", parent: nil, color: name, symbol: "")
                                Button {
                                    save(color: name, symbol: deck.symbol)
                                } label: {
                                    Circle()
                                        .fill(swatch.tint.gradient)
                                        .frame(width: 32, height: 32)
                                        .overlay {
                                            if name == deck.color {
                                                Circle().strokeBorder(.primary.opacity(0.6), lineWidth: 2.5).padding(-4)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(name)
                                .accessibilityAddTraits(name == deck.color ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 6)
                    }
                    Section("Symbol") {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 10) {
                            Button {
                                save(color: deck.color, symbol: "")
                            } label: {
                                Text(deck.name.prefix(1).uppercased())
                                    .font(.title3.weight(.semibold))
                                    .frame(width: 34, height: 34)
                                    .background(deck.symbol.isEmpty ? Color.quietFill : .clear, in: .circle)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("First letter")
                            ForEach(Self.suggestions, id: \.self) { emoji in
                                Button {
                                    save(color: deck.color, symbol: emoji)
                                } label: {
                                    Text(emoji)
                                        .font(.title3)
                                        .frame(width: 34, height: 34)
                                        .background(deck.symbol == emoji ? Color.quietFill : .clear, in: .circle)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                        .padding(.vertical, 4)
                        TextField("Any other emoji", text: $symbol)
                            .onSubmit { save(color: deck.color, symbol: String(symbol.prefix(1))) }
                            .onChange(of: symbol) { _, typed in
                                // One emoji; a flag is one character too.
                                if let first = typed.first { save(color: deck.color, symbol: String(first)) }
                            }
                    }
                }
                .formStyle(.grouped)
                .navigationTitle("Colour and Symbol")
                .inlineTitle()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
            }
            #if os(macOS)
            .frame(minWidth: 380, minHeight: 520)
            #endif
        }
    }

    private func save(color: String, symbol: String) {
        Task { await library.setDeckStyle(deckID, color: color, symbol: symbol) }
    }
}
