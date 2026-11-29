// A card on a deck page, edited in place (PRODUCT.md, principle 6): the front on top, the back
// below, as in a session but uncovered. A side shows its Markdown until tapped, then its text.

import SwiftUI

/// Which side of which slot has the keyboard; the deck page moves it with Next.
enum CardField: Hashable {
    case front(UUID)
    case back(UUID)
}

struct CardEditor: View {
    @Bindable var slot: CardSlot
    let focus: FocusState<CardField?>.Binding

    var body: some View {
        VStack(spacing: 0) {
            SideEditor(text: $slot.front, placeholder: "Front", font: .title3.weight(.semibold),
                       field: .front(slot.id), focus: focus)
            Divider().padding(.horizontal, 16)
            SideEditor(text: $slot.back, placeholder: slot.isDraft ? "Back · draft" : "Back", font: .body,
                       field: .back(slot.id), focus: focus)
        }
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemGroupedBackground))
        )
        .overlay {
            if slot.isDraft {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .strokeBorder(Color.orange, style: StrokeStyle(lineWidth: 1.5, dash: [6, 4]))
            }
        }
        .overlay(alignment: .topTrailing) {
            if slot.isDraft {
                Text("Draft")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Color.orange.opacity(0.14), in: .capsule)
                    .padding(8)
            }
        }
    }
}

private struct SideEditor: View {
    @Binding var text: String
    let placeholder: String
    let font: Font
    let field: CardField
    let focus: FocusState<CardField?>.Binding

    var body: some View {
        let editing = focus.wrappedValue == field || text.isEmpty
        ZStack {
            // Always laid out, so focusing it from the rendered text keeps the card's height.
            TextField(placeholder, text: $text, axis: .vertical)
                .font(font)
                .multilineTextAlignment(.center)
                // Cards mix German and English; corrections in either language spoil the other.
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .focused(focus, equals: field)
                .opacity(editing ? 1 : 0)
            if !editing {
                MarkdownText(text)
                    .font(font)
                    .frame(maxWidth: .infinity)
                    .contentShape(.rect)
                    .onTapGesture { focus.wrappedValue = field }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 14)
    }
}
