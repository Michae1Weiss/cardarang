// The Decks tab: the top-level decks under a title as Photos' library has it; the study button
// for all of them and + for a new deck beside the title (PRODUCT.md, principle 1).

import SwiftUI

struct HomeView: View {
    let library: Library
    @Binding var path: [Route]
    @State private var creating = false

    var body: some View {
        List {
            if let failure = library.failure {
                Text(failure).foregroundStyle(.red)
            }
            if creating || !library.decks.isEmpty {
                Section {
                    DeckRows(library: library, creating: $creating)
                }
            }
        }
        .overlay {
            if library.decks.isEmpty && !creating && library.outlook != nil {
                ContentUnavailableView("No decks", systemImage: "rectangle.stack",
                                       description: Text("Create a deck with +."))
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Decks")
        .modifier(Subtitle(text: subtitle))
        // Large, yet in the row of the buttons, as Photos: no line of its own.
        .toolbarTitleDisplayMode(.inlineLarge)
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                StudyButton(outlook: library.outlook) {
                    endEditing()
                    path.append(.study(nil))
                }
            }
            ToolbarItem(placement: .primaryAction) {
                // While a deck is named, the same place ends it, as in Notes.
                if creating {
                    Button("Done", systemImage: "checkmark") { endEditing() }
                } else {
                    Button("New deck", systemImage: "plus") { creating = true }
                }
            }
        }
        .onAppear { Task { await library.refresh() } }
    }

    /// Small under the title, as Photos' count: all cards, and how many are ready now.
    private var subtitle: String {
        let cards = library.cardCount == 1 ? "1 card" : "\(library.cardCount) cards"
        guard let ready = library.outlook?.readyCount, ready > 0 else { return cards }
        return "\(cards) · \(ready) to study"
    }
}

/// The navigation subtitle of iOS 26; nothing before it.
struct Subtitle: ViewModifier {
    let text: String

    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.navigationSubtitle(text)
        } else {
            content
        }
    }
}
