// The first screen: the button that starts studying all decks (PRODUCT.md, principle 1), then
// the top-level decks.

import SwiftUI

struct HomeView: View {
    let library: Library
    @Binding var path: [Route]

    var body: some View {
        List {
            Section {
                StudyButton(counts: library.counts) { path.append(.study(nil)) }
                    .disabled(library.core == nil)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 8, leading: 0, bottom: 8, trailing: 0))
            } footer: {
                if let failure = library.failure {
                    Text(failure).foregroundStyle(.red)
                }
            }

            Section("Decks") {
                DeckRows(library: library, parent: nil)
            }
        }
        .navigationTitle("Cardarang")
        .onAppear { Task { await library.refresh() } }
    }
}
