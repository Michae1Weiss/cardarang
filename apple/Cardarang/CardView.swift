// One card: the front on top, the back below, the back covered until uncovered
// (PRODUCT.md, principle 7). Draws text only, media follow; StudyView owns the gestures.

import SwiftUI

struct CardView: View {
    let card: Card
    let revealed: Bool
    /// The grade given before, shown on a card seen again after going back.
    var answer: Answer? = nil
    /// How far the card is dragged toward a grade: -1 is the Forgot threshold, 1 the Knew one.
    let pull: Double

    var body: some View {
        VStack(spacing: 0) {
            side(card.front.text, font: .title.weight(.semibold))
            Divider().padding(.horizontal, 24)
            side(card.back.text, font: .title2)
                .overlay {
                    // The back is laid out even while covered, so uncovering moves nothing.
                    cover.opacity(revealed ? 0 : 1)
                }
        }
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        )
        .overlay(alignment: .top) {
            if let answer { badge(answer) }
        }
        .overlay { gradeTint }
        .animation(.easeOut(duration: 0.15), value: revealed)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(revealed ? "\(front), \(back)" : front)
        .accessibilityValue(answer.map { $0 == .knew ? "Graded: knew it" : "Graded: forgot it" } ?? "")
        .accessibilityHint(revealed ? "Swipe right if you knew it, left if not" : "Tap to uncover the answer")
    }

    private var front: String { MarkdownText.plain(card.front.text) }
    private var back: String { MarkdownText.plain(card.back.text) }

    private func side(_ text: String, font: Font) -> some View {
        MarkdownText(text)
            .font(font)
            .padding(24)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var cover: some View {
        RoundedRectangle(cornerRadius: 20, style: .continuous)
            // Opaque: the system fill colours are translucent and would let the answer through.
            .fill(Color(.systemGray5))
            .overlay {
                Text("Tap to uncover")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding(16)
    }

    private func badge(_ answer: Answer) -> some View {
        let knew = answer == .knew
        return Text(knew ? "Knew" : "Forgot")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(knew ? Color.green : Color.red)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background((knew ? Color.green : Color.red).opacity(0.14), in: .capsule)
            .padding(.top, 16)
    }

    private var gradeTint: some View {
        let knew = pull > 0
        let strength = min(abs(pull), 1)
        return RoundedRectangle(cornerRadius: 28, style: .continuous)
            .fill((knew ? Color.green : Color.red).opacity(0.18 * strength))
            .overlay(alignment: knew ? .topLeading : .topTrailing) {
                Text(knew ? "Knew" : "Forgot")
                    .font(.headline)
                    .foregroundStyle(knew ? Color.green : Color.red)
                    .padding(20)
                    .opacity(strength)
            }
            .allowsHitTesting(false)
    }
}
