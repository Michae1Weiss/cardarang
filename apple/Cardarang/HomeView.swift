// The first screen: today's cards across all decks with the study button (PRODUCT.md,
// principle 1), then the top-level decks, and + to create one.

import SwiftUI

struct HomeView: View {
    let library: Library
    @Binding var path: [Route]
    @State private var creating = false

    var body: some View {
        List {
            Section {
                TodayCard(outlook: library.outlook) { path.append(.study(nil)) }
                    .bareRow()
            } footer: {
                if let failure = library.failure {
                    Text(failure).foregroundStyle(.red)
                }
            }
            if creating || !library.decks.isEmpty {
                Section("Decks") {
                    DeckRows(library: library, parent: nil, creating: $creating)
                }
            }
            Section {
                NavigationLink(value: Route.trash) {
                    Label("Recently Deleted", systemImage: "trash")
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
        .navigationTitle("Cardarang")
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("New deck", systemImage: "plus") { creating = true }
            }
        }
        .onAppear { Task { await library.refresh() } }
    }
}
