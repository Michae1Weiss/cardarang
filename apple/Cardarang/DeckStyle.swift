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
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let deck = library.deck(deckID) {
            NavigationStack {
                Form {
                    DeckLookSections(
                        name: deck.name,
                        color: Binding { deck.color } set: { save(color: $0, symbol: deck.symbol) },
                        symbol: Binding { deck.symbol } set: { save(color: deck.color, symbol: $0) })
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

/// A new deck, as Reminders makes a new list: its name, colour and symbol in one sheet.
struct NewDeckSheet: View {
    let library: Library
    /// Called with the new deck's id once it is created.
    var created: (String) -> Void = { _ in }
    @State private var name = ""
    @State private var color: String
    @State private var symbol = ""
    @Environment(\.dismiss) private var dismiss

    init(library: Library, created: @escaping (String) -> Void = { _ in }) {
        self.library = library
        self.created = created
        // A colour no deck has yet, so a new deck stands out from the start.
        let used = Set(library.decks.map(\.color))
        _color = State(initialValue: deckColors().first { !used.contains($0) && $0 != "gray" } ?? "blue")
    }

    private var trimmed: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                DeckLookSections(name: trimmed.isEmpty ? "Deck" : trimmed, color: $color, symbol: $symbol,
                                 naming: $name, submit: create)
            }
            .formStyle(.grouped)
            .navigationTitle("New Deck")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create", action: create)
                        .disabled(trimmed.isEmpty)
                }
            }
        }
        #if os(macOS)
        .frame(minWidth: 380, minHeight: 600)
        #endif
    }

    private func create() {
        guard !trimmed.isEmpty else { return }
        let (name, color, symbol) = (trimmed, color, symbol)
        dismiss()
        Task {
            guard let id = await library.createDeck(name) else { return }
            await library.setDeckStyle(id, color: color, symbol: symbol)
            created(id)
        }
    }
}

/// The icon as it will look, the colours and the symbols: shared by a new deck and an existing one.
private struct DeckLookSections: View {
    let name: String
    @Binding var color: String
    @Binding var symbol: String
    /// For a new deck: its name typed under the icon, as Reminders names a new list.
    var naming: Binding<String>? = nil
    var submit: () -> Void = {}
    @State private var typed = ""
    @FocusState private var nameFocused: Bool

    /// Flags of the languages one learns most, then a few subjects: with the first letter, two
    /// rows of eight. Any other emoji can be typed.
    private static let suggestions = ["🇩🇪", "🇬🇧", "🇺🇸", "🇫🇷", "🇪🇸", "🇮🇹", "🇳🇱", "🇺🇦",
                                      "📚", "💬", "🧠", "🍎", "✈️", "💼", "🎵"]

    var body: some View {
        let preview = Deck(id: "", name: name, parent: nil, color: color, symbol: symbol)
        Section {
            VStack(spacing: 14) {
                DeckIcon(deck: preview, size: 72)
                if let naming {
                    TextField("Deck Name", text: naming)
                        // A Mac form puts a label beside the field and the text at the right.
                        .labelsHidden()
                        .font(.title3.weight(.semibold))
                        .multilineTextAlignment(.center)
                        .textFieldStyle(.plain)
                        // Deck names are often German or English words that autocorrect would change.
                        .autocorrectionDisabled()
                        .focused($nameFocused)
                        .onSubmit(submit)
                        .padding(.vertical, 12)
                        .background(Color.quietFill, in: .rect(cornerRadius: 12, style: .continuous))
                        .task {
                            // Once the sheet has settled, or the field does not take the focus.
                            try? await Task.sleep(for: .milliseconds(400))
                            nameFocused = true
                        }
                } else {
                    Text(name).font(.headline)
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
        }
        Section("Colour") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                ForEach(deckColors(), id: \.self) { name in
                    let swatch = Deck(id: "", name: "", parent: nil, color: name, symbol: "")
                    Button {
                        color = name
                    } label: {
                        Circle()
                            .fill(swatch.tint.gradient)
                            .frame(width: 32, height: 32)
                            .overlay {
                                if name == color {
                                    Circle().strokeBorder(.primary.opacity(0.6), lineWidth: 2.5).padding(-4)
                                }
                            }
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(name)
                    .accessibilityAddTraits(name == color ? .isSelected : [])
                }
            }
            .padding(.vertical, 6)
        }
        Section("Symbol") {
            LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 8), spacing: 10) {
                Button {
                    symbol = ""
                } label: {
                    Text(name.prefix(1).uppercased())
                        .font(.title3.weight(.semibold))
                        .frame(width: 34, height: 34)
                        .background(symbol.isEmpty ? Color.quietFill : .clear, in: .circle)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("First letter")
                ForEach(Self.suggestions, id: \.self) { emoji in
                    Button {
                        symbol = emoji
                    } label: {
                        Text(emoji)
                            .font(.title3)
                            .frame(width: 34, height: 34)
                            .background(symbol == emoji ? Color.quietFill : .clear, in: .circle)
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.vertical, 4)
            TextField("Any other emoji", text: $typed)
                .onChange(of: typed) { _, typed in
                    // One emoji; a flag is one character too.
                    if let first = typed.first { symbol = String(first) }
                }
        }
    }
}
