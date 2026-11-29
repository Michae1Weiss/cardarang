// A study session over all decks: tap or Space uncovers, a swipe grades the card, stores the
// answer in the core and throws the card; the core picks the next one.

import SwiftUI

struct StudyView: View {
    let library: Library
    /// `nil` while the first card loads; `.some(nil)` when nothing is left for now.
    @State private var card: Card??
    @State private var revealed = Debug.reveal
    @State private var offset = CGSize(width: Debug.drag, height: 0)
    @State private var gradedCount = 0
    @FocusState private var focused: Bool
    @Environment(\.dismiss) private var dismiss

    /// A drag past this fraction of the width grades the card when released.
    private let throwFraction: CGFloat = 0.18

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            Group {
                if let failure = library.failure {
                    ContentUnavailableView(
                        "Cannot study", systemImage: "exclamationmark.triangle", description: Text(failure))
                } else if case let .some(.some(card)) = card {
                    CardView(card: card, revealed: revealed, pull: offset.width / (width * throwFraction))
                        // A new identity per card, so the next one appears in place
                        // instead of animating back from where the last was thrown.
                        .id(card.id)
                        .frame(maxWidth: 620)
                        .padding(.horizontal, 20)
                        .padding(.vertical, 16)
                        .offset(offset)
                        .rotationEffect(.degrees(Double(offset.width / width) * 16))
                        .onTapGesture { revealed.toggle() }
                        .gesture(drag(card, width: width))
                } else if card != nil {
                    ContentUnavailableView("Nothing left for now", systemImage: "checkmark.circle")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationBarTitleDisplayMode(.inline)
        // Without the system back button there is no back swipe either, which from iOS 26 starts
        // anywhere on the screen and would take a swipe right away from grading.
        .navigationBarBackButtonHidden()
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                Button("Close", systemImage: "xmark") { dismiss() }
            }
        }
        .sensoryFeedback(.impact(weight: .light), trigger: gradedCount)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(.space) {
            revealed.toggle()
            return .handled
        }
        .task {
            if let next = await library.run({ try $0.nextCard(scope: nil, now: .current) }) {
                card = .some(next)
            }
        }
    }

    private func drag(_ card: Card, width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { offset = $0.translation }
            .onEnded { value in
                let dx = value.translation.width
                let flick = value.predictedEndTranslation.width
                if abs(dx) > width * throwFraction || abs(flick) > width * 0.6 {
                    grade(card, (dx + flick) > 0 ? .knew : .forgot, width: width)
                } else {
                    withAnimation(.spring(duration: 0.25)) { offset = .zero }
                }
            }
    }

    private func grade(_ card: Card, _ answer: Answer, width: CGFloat) {
        gradedCount += 1
        // Stored while the card flies out; the next card is shown once both are done.
        let next = Task {
            await library.run { collection in
                _ = try collection.answer(card: card.id, answer: answer, now: .current)
                return try collection.nextCard(scope: nil, now: .current)
            }
        }
        let direction: CGFloat = answer == .knew ? 1 : -1
        withAnimation(.easeIn(duration: 0.18)) {
            offset = CGSize(width: direction * width * 1.5, height: offset.height)
        } completion: {
            Task {
                let loaded = await next.value
                var instant = Transaction()
                instant.disablesAnimations = true
                withTransaction(instant) {
                    if let loaded { self.card = .some(loaded) }
                    offset = .zero
                    revealed = false
                }
            }
        }
    }
}
