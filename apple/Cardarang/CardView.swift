// One card: the front at the top, as tall as its text, and the back below it, covered by a
// sticky note until uncovered (PRODUCT.md, principle 7). Each side shows its text and pictures
// in turn; StudyView owns the gestures.

import SwiftUI

struct CardView: View {
    let card: Card
    let revealed: Bool
    /// The grade given before, shown on a card seen again after going back.
    var answer: Answer? = nil

    var body: some View {
        VStack(spacing: 0) {
            SideView(parts: SideView.parts(card.front), font: SideStyle.front.font)
            .padding(.horizontal, 24)
            // Room for the grade mark in the corner, only on a card that has one.
            .padding(.trailing, answer == nil ? 0 : 28)
            .padding(.top, 24)
            .padding(.bottom, 20)
            .frame(maxWidth: .infinity, alignment: .leading)
            Divider().padding(.horizontal, 24)
            SideView(parts: SideView.parts(card.back), font: SideStyle.back.font)
            .padding(24)
            // As on the deck page: the answer starts under the line and reads downward.
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            // Over the whole back, so no answer shows around it whatever its length: its top
            // well above the answer's, as the tilt lowers one corner on a wide card.
            .overlay {
                StickyNote(peeled: revealed)
                    .padding(.horizontal, 18)
                    .padding(.top, 12)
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
}

extension Answer {
    /// A check for knew, a loop for forgot: the card comes round again.
    var symbol: String { self == .knew ? "checkmark" : "arrow.counterclockwise" }
    /// As Mail's swipe actions: green, and orange rather than a warning red.
    var tint: Color { self == .knew ? .green : .orange }
}

/// A side as it is studied and as a deck page shows it outside editing: its text and pictures
/// in the order the core gives (ADR 0015).
struct SideView: View {
    let parts: [SidePart]
    let font: Font
    /// What a tap on a picture does; `nil` leaves taps to the card.
    var tapPicture: ((String) -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(Array(Self.rows(parts).enumerated()), id: \.offset) { _, row in
                switch row {
                case let .text(text):
                    MarkdownText(text).font(font)
                case let .pictures(ids, looks) where ids.count == 1:
                    MediaList(ids: ids, widths: looks.widths, borders: looks.borders, tap: tapPicture)
                case let .pictures(ids, looks):
                    MediaRow(ids: ids, widths: looks.widths, borders: looks.borders, tap: tapPicture)
                }
            }
        }
    }

    private enum Row {
        case text(String)
        case pictures([String], Looks)
    }

    /// The widths and borders given to the pictures of a row, by media id.
    private struct Looks {
        var widths: [String: UInt32] = [:]
        var borders: [String: PictureBorder] = [:]
    }

    /// The parts with each picture that stands beside the one before it put in that one's row.
    private static func rows(_ parts: [SidePart]) -> [Row] {
        var rows: [Row] = []
        for part in parts {
            switch part {
            case let .text(text):
                rows.append(.text(text))
            case let .picture(id, width, beside, border):
                if beside, case .pictures(var ids, var looks) = rows.last {
                    ids.append(id)
                    looks.widths[id] = width
                    looks.borders[id] = border
                    rows[rows.count - 1] = .pictures(ids, looks)
                } else {
                    var looks = Looks()
                    looks.widths[id] = width
                    looks.borders[id] = border
                    rows.append(.pictures([id], looks))
                }
            }
        }
        return rows
    }

    static func parts(_ side: Side) -> [SidePart] {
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
