// The first screen: the top-level decks, the study button for all of them and + for a new deck
// in the navigation bar (PRODUCT.md, principle 1), and Recently Deleted under the decks.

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
                Section("Decks") {
                    DeckRows(library: library, parent: nil, creating: $creating)
                    // The last row of the list, as in Notes, and only while it has cards.
                    if library.deletedCount > 0 {
                        NavigationLink(value: Route.trash) {
                            HStack {
                                Label("Recently Deleted", systemImage: "trash")
                                Spacer()
                                Text("\(library.deletedCount)").monospacedDigit().foregroundStyle(.secondary)
                            }
                        }
                        .frame(minHeight: DeckRows.rowHeight)
                    }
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
                if !creating {
                    StudyButton(outlook: library.outlook) { path.append(.study(nil)) }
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
}
