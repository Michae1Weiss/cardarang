// The capture form of the share extension and the in-app capture sheet: the front of a new
// draft and the deck it lands in (PRODUCT.md 4.2). The deck is the last one used until another
// is picked.

import SwiftUI

struct CaptureForm: View {
    let decks: [DeckChoice]
    /// Saves the front into the deck; `false` keeps the form open.
    let save: (String, String?) async -> Bool
    let cancel: () -> Void

    @State private var front: String
    @State private var deck: String?
    @State private var saving = false
    @FocusState private var focused: Bool

    init(front: String = "", decks: [DeckChoice],
         save: @escaping (String, String?) async -> Bool, cancel: @escaping () -> Void) {
        self.decks = decks
        self.save = save
        self.cancel = cancel
        _front = State(initialValue: front)
        _deck = State(initialValue: DeckChoice.preferred(in: decks))
    }

    private var trimmed: String { front.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Word or phrase", text: $front, axis: .vertical)
                        .lineLimit(1...6)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit(commit)
                } footer: {
                    Text("Saved as a draft: add the back later.")
                }
                if !decks.isEmpty {
                    Section {
                        Picker("Deck", selection: $deck) {
                            ForEach(decks) { choice in
                                Text(choice.path).tag(Optional(choice.id))
                            }
                        }
                    }
                }
            }
            .navigationTitle("New Draft")
            #if os(iOS)
            .navigationBarTitleDisplayMode(.inline)
            #endif
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel, action: cancel)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add", action: commit)
                        .disabled(trimmed.isEmpty || saving)
                }
            }
        }
        .onAppear { focused = true }
    }

    private func commit() {
        guard !trimmed.isEmpty, !saving else { return }
        saving = true
        Task {
            if await save(trimmed, deck) {
                AppGroup.lastDeck = deck
            }
            saving = false
        }
    }
}
