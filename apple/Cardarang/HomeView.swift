// The first screen: the button that starts studying (PRODUCT.md, principle 1).

import SwiftUI

struct HomeView: View {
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

            Text("\(SampleCards.all.count) cards for today")
                .foregroundStyle(.secondary)
        }
        .padding(24)
        .frame(maxHeight: .infinity, alignment: .top)
        .padding(.top, 40)
        .navigationTitle("Cardarang")
        .navigationDestination(isPresented: $studying) {
            StudyView(cards: SampleCards.all)
        }
    }
}

#Preview {
    NavigationStack { HomeView() }
}
