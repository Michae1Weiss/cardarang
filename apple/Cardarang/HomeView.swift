// The first screen: the top-level decks, with the study bar for all of them at the bottom
// (PRODUCT.md, principle 1) and + to create a deck.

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
            DeckRows(library: library, parent: nil, creating: $creating)
        }
        .overlay {
            if library.decks.isEmpty && !creating && library.counts != nil {
                ContentUnavailableView("No decks", systemImage: "rectangle.stack",
                                       description: Text("Create a deck with +."))
            }
        }
        .scrollDismissesKeyboard(.interactively)
        .navigationTitle("Cardarang")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New deck", systemImage: "plus") { creating = true }
            }
        }
        .safeAreaInset(edge: .bottom) {
            // Out of the way while a deck is named: above the keyboard it would cover the list.
            if !creating {
                StudyBar(counts: library.counts) { path.append(.study(nil)) }
            }
        }
        .onAppear { Task { await library.refresh() } }
    }
}
