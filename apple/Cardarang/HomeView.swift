// The first screen: the button that starts studying (PRODUCT.md, principle 1).

import SwiftUI

struct HomeView: View {
    let library: Library
    @State private var studying = Debug.openStudy

    var body: some View {
        VStack(spacing: 12) {
            Button {
                studying = true
            } label: {
                Text("Study")
                    .font(.title2.weight(.semibold))
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(library.core == nil)

            Text(summary)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.top, 40)
        .navigationTitle("Cardarang")
        .navigationDestination(isPresented: $studying) {
            StudyView(library: library)
        }
        .task(id: studying) {
            if !studying { await library.refresh() }
        }
    }

    private var summary: String {
        if let failure = library.failure { return failure }
        // A space keeps the line's height while loading, so nothing moves (principle 2).
        guard let counts = library.counts else { return " " }
        return switch counts.due + counts.new {
        case 0: "Nothing to study for now"
        case 1: "1 card for today"
        case let n: "\(n) cards for today"
        }
    }
}
