// One card: the front at the top, as tall as its text, and the back below it, covered by a
// sticky note until uncovered (PRODUCT.md, principle 7). Each side shows its text and pictures
// in turn; StudyView owns the gestures.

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
            SideView(side: card.front, font: .title2.weight(.semibold))
            .padding(.horizontal, 24)
            // Room for the grade mark in the corner, only on a card that has one.
            .padding(.trailing, answer == nil ? 0 : 28)
            .padding(.top, 24)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider().padding(.horizontal, 24)
            SideView(side: card.back, font: .title3)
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
        .overlay(alignment: .topTrailing) {
            if let answer { mark(answer) }
        }
        .overlay { watermark }
        .animation(.easeOut(duration: 0.22), value: revealed)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(revealed ? "\(front), \(back)" : front)
        .accessibilityValue(answer.map { $0 == .knew ? "Graded: knew it" : "Graded: forgot it" } ?? "")
        .accessibilityHint(revealed ? "Swipe right if you knew it, left if not" : "Tap to uncover the answer")
    }

    private var front: String { MarkdownText.plain(card.front.text) }
    private var back: String { MarkdownText.plain(card.back.text) }

    /// The grade given before, as a small sign in the corner.
    private func mark(_ answer: Answer) -> some View {
        Image(systemName: answer.symbol)
            .font(.title3)
            .foregroundStyle(answer.tint)
            .padding(16)
    }

    /// A large faint sign in the middle of the card, coming in only on the side it is dragged
    /// toward, so a card swinging back through the middle never shows both.
    private var watermark: some View {
        let strength = min(abs(pull), 1)
        let answer: Answer = pull >= 0 ? .knew : .forgot
        return Image(systemName: answer.symbol)
            .font(.system(size: 120, weight: .semibold))
            .foregroundStyle(answer.tint)
            .opacity(0.45 * strength)
            .scaleEffect(0.8 + 0.2 * strength)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

extension Answer {
    /// A check for knew, a loop for forgot: the card comes round again.
    var symbol: String { self == .knew ? "checkmark" : "arrow.counterclockwise" }
    /// Calm colours, not a traffic light.
    var tint: Color { self == .knew ? .teal : .pink }
}

/// A side as it is studied: its text and pictures in the order the core gives (ADR 0015).
private struct SideView: View {
    let side: Side
    let font: Font

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                switch part {
                case let .text(text):
                    MarkdownText(text).font(font)
                case let .picture(id, width):
                    MediaList(ids: [id], widths: width.map { [id: $0] } ?? [:])
                }
            }
        }
    }

    private var parts: [SidePart] {
        (try? sideParts(side: side)) ?? [.text(text: side.text)]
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
