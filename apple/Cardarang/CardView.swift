// One card: the front at the top, as tall as its text, and the back below it, covered by a
// sticky note until uncovered (PRODUCT.md, principle 7). Each side's media follow its text;
// StudyView owns the gestures.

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
            VStack(alignment: .leading, spacing: 12) {
                MarkdownText(card.front.text)
                    .font(.title2.weight(.semibold))
                MediaList(ids: card.front.media, widths: card.front.widths)
            }
            .padding(.horizontal, 24)
            // Room above the front for the grade badge and the drag labels.
            .padding(.top, 52)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider().padding(.horizontal, 24)
            VStack(alignment: .leading, spacing: 12) {
                MarkdownText(card.back.text)
                    .font(.title3)
                MediaList(ids: card.back.media, widths: card.back.widths)
            }
            .padding(24)
            // As on the deck page: the answer starts under the line and reads downward.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // Over the whole back, so no answer shows around it whatever its length.
            .overlay {
                StickyNote(peeled: revealed)
                    .padding(.horizontal, 18)
                    .padding(.top, 26)
                    .padding(.bottom, 22)
            }
        }
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color.groupedSurface)
                .shadow(color: .black.opacity(0.12), radius: 12, y: 4)
        )
        .overlay(alignment: .top) {
            if let answer { badge(answer) }
        }
        .overlay { gradeTint }
        .animation(.easeOut(duration: 0.22), value: revealed)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(revealed ? "\(front), \(back)" : front)
        .accessibilityValue(answer.map { $0 == .knew ? "Graded: knew it" : "Graded: forgot it" } ?? "")
        .accessibilityHint(revealed ? "Swipe right if you knew it, left if not" : "Tap to uncover the answer")
    }

    private var front: String { MarkdownText.plain(card.front.text) }
    private var back: String { MarkdownText.plain(card.back.text) }

    private func badge(_ answer: Answer) -> some View {
        let knew = answer == .knew
        return Text(knew ? "Knew" : "Forgot")
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(knew ? Color.green : Color.red)
            .padding(.horizontal, 12)
            .padding(.vertical, 5)
            .background((knew ? Color.green : Color.red).opacity(0.14), in: .capsule)
            .padding(.top, 14)
    }

    /// One label per direction, each fading in only on its own side, so a card swinging back
    /// through the middle never shows both.
    private var gradeTint: some View {
        let knew = min(max(pull, 0), 1)
        let forgot = min(max(-pull, 0), 1)
        return ZStack {
            RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color.green.opacity(0.18 * knew))
            RoundedRectangle(cornerRadius: 28, style: .continuous).fill(Color.red.opacity(0.18 * forgot))
        }
        .overlay(alignment: .topLeading) { label("Knew", .green).opacity(knew) }
        .overlay(alignment: .topTrailing) { label("Forgot", .red).opacity(forgot) }
        .allowsHitTesting(false)
    }

    private func label(_ text: String, _ color: Color) -> some View {
        Text(text)
            .font(.headline)
            .foregroundStyle(color)
            .padding(20)
    }
}

/// A yellow sticky note with a strip of tape, filling whatever it overlays.
private struct StickyNote: View {
    let peeled: Bool

    private static let paper = Color(red: 0.98, green: 0.91, blue: 0.63)
    #if os(macOS)
    private static let peelHint = "click or press Space to peel off"
    #else
    private static let peelHint = "tap to peel off"
    #endif
    private static let ink = Color(red: 0.48, green: 0.41, blue: 0.17)

    var body: some View {
        Rectangle()
            .fill(Self.paper)
            .shadow(color: .black.opacity(0.18), radius: 3, x: 1, y: 2)
            .overlay {
                Text(Self.peelHint)
                    .font(.footnote)
                    .foregroundStyle(Self.ink)
            }
            .overlay(alignment: .top) {
                Rectangle()
                    .fill(Color(white: 0.9, opacity: 0.85))
                    .frame(width: 72, height: 22)
                    .rotationEffect(.degrees(3))
                    .offset(y: -11)
            }
            .rotationEffect(.degrees(peeled ? 4 : -1))
            .offset(y: peeled ? 90 : 0)
            .opacity(peeled ? 0 : 1)
            .allowsHitTesting(false)
    }
}
