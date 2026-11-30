// The Progress tab. For now its Utilities: Recently Deleted, as Photos keeps it under its
// collections, apart from the library itself.

import SwiftUI

struct ProgressPage: View {
    let library: Library

    var body: some View {
        List {
            Section("Utilities") {
                NavigationLink(value: Route.trash) {
                    HStack {
                        Label("Recently Deleted", systemImage: "trash")
                        Spacer()
                        if library.deletedCount > 0 {
                            Text("\(library.deletedCount)").monospacedDigit().foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        .navigationTitle("Progress")
        .onAppear { Task { await library.refresh() } }
    }
}
