// A study session over sample cards: tap or Space uncovers, a swipe grades and throws the
// card. Answers are not stored until the Rust core is in the app.

import SwiftUI

struct StudyView: View {
    @State private var queue: [SampleCard]
    @State private var revealed = Debug.reveal
    @State private var offset = CGSize(width: Debug.drag, height: 0)
    @State private var gradedCount = 0
    @FocusState private var focused: Bool

    /// A drag past this fraction of the width grades the card when released.
    private let throwFraction: CGFloat = 0.18

    init(cards: [SampleCard]) {
        _queue = State(initialValue: cards)
    }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            Group {
                if let card = queue.first {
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
                        .gesture(drag(width: width))
                } else {
                    ContentUnavailableView("Nothing left for now", systemImage: "checkmark.circle")
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .background(Color(.systemGroupedBackground))
        .navigationTitle(queue.isEmpty ? "" : "\(queue.count) left")
        .navigationBarTitleDisplayMode(.inline)
        .sensoryFeedback(.impact(weight: .light), trigger: gradedCount)
        .focusable()
        .focusEffectDisabled()
        .focused($focused)
        .onAppear { focused = true }
        .onKeyPress(.space) {
            revealed.toggle()
            return .handled
        }
    }

    private func drag(width: CGFloat) -> some Gesture {
        DragGesture(minimumDistance: 6)
            .onChanged { offset = $0.translation }
            .onEnded { value in
                let dx = value.translation.width
                let flick = value.predictedEndTranslation.width
                if abs(dx) > width * throwFraction || abs(flick) > width * 0.6 {
                    grade((dx + flick) > 0 ? .knew : .forgot, width: width)
                } else {
                    withAnimation(.spring(duration: 0.25)) { offset = .zero }
                }
            }
    }

    private func grade(_ answer: Answer, width: CGFloat) {
        gradedCount += 1
        let direction: CGFloat = answer == .knew ? 1 : -1
        withAnimation(.easeIn(duration: 0.18)) {
            offset = CGSize(width: direction * width * 1.5, height: offset.height)
        } completion: {
            var instant = Transaction()
            instant.disablesAnimations = true
            withTransaction(instant) {
                queue.removeFirst()
                offset = .zero
                revealed = false
            }
        }
    }
}

#Preview {
    NavigationStack { StudyView(cards: SampleCards.all) }
}
