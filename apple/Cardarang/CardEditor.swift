// A card on a deck page, edited in place (PRODUCT.md, principle 6). Shaped like the card in a
// session: at least square, the front at the top, the back below it, uncovered. A side shows its
// Markdown until tapped, then its text; its media follow, each removed from its context menu.

import SwiftUI

/// Which side of which slot has the keyboard; the deck page moves it with + and ends it with Done.
enum CardField: Hashable {
    case front(UUID)
    case back(UUID)
}

struct CardEditor: View {
    @Bindable var slot: CardSlot
    let focus: FocusState<CardField?>.Binding
    @State private var width: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            SideEditor(text: $slot.front, selection: $slot.frontSelection, media: $slot.frontMedia,
                       placeholder: slot.card == nil ? "New card" : "Front",
                       font: .title2.weight(.semibold), field: .front(slot.id), focus: focus, fills: false)
                .padding(.top, 20)
            Divider().padding(.horizontal, 24)
            SideEditor(text: $slot.back, selection: $slot.backSelection, media: $slot.backMedia,
                       placeholder: "Back", font: .title3,
                       field: .back(slot.id), focus: focus, fills: true)
        }
        // A front is one line: Return goes on to the back, as in a form.
        .onChange(of: slot.front) { _, front in
            if front.contains("\n") {
                slot.front = front.replacingOccurrences(of: "\n", with: "")
                focus.wrappedValue = .back(slot.id)
            }
        }
        .frame(maxWidth: .infinity, minHeight: width)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .overlay { outline }
        .overlay(alignment: .topTrailing) {
            if slot.isDraft {
                Text("Draft")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.14), in: .capsule)
                    .padding(14)
            }
        }
    }

    /// Dashed: orange around a draft, grey around the empty card that takes the next one.
    @ViewBuilder
    private var outline: some View {
        if slot.isDraft || slot.card == nil {
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .strokeBorder(slot.isDraft ? Color.orange : Color(.separator),
                              style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
        }
    }
}

private struct SideEditor: View {
    @Binding var text: String
    @Binding var selection: TextSelection?
    @Binding var media: [String]
    let placeholder: String
    let font: Font
    let field: CardField
    let focus: FocusState<CardField?>.Binding
    /// The back takes the card's remaining height, its text at the top, growing down; the front
    /// only its text's height.
    let fills: Bool

    var body: some View {
        let editing = focus.wrappedValue == field || text.isEmpty
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                // Always laid out, so focusing it from the rendered text keeps the card's height.
                TextField(placeholder, text: $text, selection: $selection, axis: .vertical)
                    .font(font)
                    .multilineTextAlignment(.leading)
                    // Cards mix German and English; corrections in either language spoil the other.
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .focused(focus, equals: field)
                    .opacity(editing ? 1 : 0)
                if !editing {
                    MarkdownText(text)
                        .font(font)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            MediaList(ids: media) { id in media.removeAll { $0 == id } }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
        // The whole side, not only its text, takes the tap: the back is mostly empty space. A
        // tap there, or on the text before it is edited, puts the cursor at the end, as a tap
        // below the text does in Notes; a tap in the text being edited places it there.
        .contentShape(.rect)
        .onTapGesture {
            selection = TextSelection(insertionPoint: text.endIndex)
            focus.wrappedValue = field
        }
    }
}
