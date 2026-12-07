// A card on a deck page, edited in place (PRODUCT.md, principle 6). Shaped like the card in a
// session: at least square, the front at the top, the back below it, uncovered. A side is its
// text and pictures in turn (ADR 0015); each text shows its Markdown until tapped, then the text,
// and while a side is edited an empty line between two pictures takes text too.

import SwiftUI
import UniformTypeIdentifiers

/// Which text of which side of which slot has the keyboard: `gap` counts the pictures above it.
/// The deck page moves it with + and ends it with Done.
enum CardField: Hashable {
    case front(UUID, gap: Int = 0)
    case back(UUID, gap: Int = 0)

    var slot: UUID {
        switch self {
        case let .front(id, _), let .back(id, _): id
        }
    }

    var gap: Int {
        switch self {
        case let .front(_, gap), let .back(_, gap): gap
        }
    }

    var isFront: Bool {
        if case .front = self { true } else { false }
    }

    /// The same side, at its first text: what names the side as a whole.
    var side: CardField { at(gap: 0) }

    func at(gap: Int) -> CardField {
        isFront ? .front(slot, gap: gap) : .back(slot, gap: gap)
    }
}

struct CardEditor: View {
    @Bindable var slot: CardSlot
    let focus: FocusState<CardField?>.Binding
    @Binding var picked: PickedPicture?
    @State private var width: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            SideEditor(draft: $slot.front, selection: $slot.frontSelection,
                       placeholder: slot.card == nil ? "New card" : "Front",
                       font: .title2.weight(.semibold), field: .front(slot.id), focus: focus, picked: $picked,
                       fills: false,
                       attach: { data in Task { await slot.attach(data, front: true) } },
                       crop: { id, unit, shown in
                           Task { await slot.crop(id, to: unit, shownWidth: shown, front: true) }
                       })
                .padding(.top, 20)
            Divider().padding(.horizontal, 24)
            SideEditor(draft: $slot.back, selection: $slot.backSelection, placeholder: "Back", font: .title3,
                       field: .back(slot.id), focus: focus, picked: $picked, fills: true,
                       attach: { data in Task { await slot.attach(data, front: false) } },
                       crop: { id, unit, shown in
                           Task { await slot.crop(id, to: unit, shownWidth: shown, front: false) }
                       })
        }
        // A front's texts are one line each: Return goes on to the back, as in a form.
        .onChange(of: slot.front.texts) { _, texts in
            if texts.contains(where: { $0.contains("\n") }) {
                slot.front.texts = texts.map { $0.replacingOccurrences(of: "\n", with: "") }
                focus.wrappedValue = .back(slot.id)
            }
        }
        .frame(maxWidth: .infinity, minHeight: width)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { width = $0 }
        .background(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .fill(Color.groupedSurface)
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
                .strokeBorder(slot.isDraft ? Color.orange : Color.hairline,
                              style: StrokeStyle(lineWidth: 1.5, dash: [6, 5]))
        }
    }
}

private struct SideEditor: View {
    @Binding var draft: SideDraft
    @Binding var selection: TextSelection?
    let placeholder: String
    let font: Font
    /// The side, at its first text.
    let field: CardField
    let focus: FocusState<CardField?>.Binding
    @Binding var picked: PickedPicture?
    /// The back takes the card's remaining height, its text at the top, growing down; the front
    /// only its text's height.
    let fills: Bool
    /// A picture or sound dropped on the side or pasted into it.
    let attach: (Data) -> Void
    let crop: (String, CGRect, CGFloat) -> Void
    @State private var dropping = false

    /// The side has the keyboard or a selected picture: its empty texts show, to type in.
    private var active: Bool {
        focus.wrappedValue?.side == field || picked?.field == field
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            ForEach(draft.texts.indices, id: \.self) { gap in
                if shows(gap) { text(gap) }
                if gap < draft.pictures.count {
                    let picture = draft.pictures[gap]
                    MediaList(ids: [picture.id], widths: picture.width.map { [picture.id: $0] } ?? [:], edits: edits)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
        // The whole side, not only its text, takes the tap: the back is mostly empty space. A
        // tap there puts the cursor at the end of the last text, as a tap below the text does
        // in Notes; a tap on a text puts it at that text's end, or where it lands once editing.
        .contentShape(.rect)
        .onTapGesture { edit(draft.texts.count - 1) }
        // Files from Finder and screenshot thumbnails dragged onto the side.
        .onDrop(of: MediaDrop.types, isTargeted: $dropping) { providers in
            MediaDrop.load(providers, into: attach)
            return true
        }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.tint, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(6)
            }
        }
        // A cursor position belongs to one text; in another it would point past its end.
        .onChange(of: focus.wrappedValue) { old, new in
            if old?.side == field, old != new { selection = nil }
        }
    }

    /// A text with words in it always shows; an empty one only while the side is edited, and the
    /// first while the side has nothing at all, for its placeholder.
    private func shows(_ gap: Int) -> Bool {
        !draft.texts[gap].isEmpty || active || (gap == 0 && draft.isEmpty)
    }

    private func text(_ gap: Int) -> some View {
        let here = field.at(gap: gap)
        let typing = focus.wrappedValue == here
        let editing = typing || draft.texts[gap].isEmpty
        return ZStack {
            // Always laid out, so focusing it from the rendered text keeps the card's height.
            TextField(gap == 0 && draft.pictures.isEmpty ? placeholder : "Text", text: $draft.texts[gap],
                      selection: typing ? $selection : .constant(nil), axis: .vertical)
                .font(font)
                .textFieldStyle(.plain)
                .multilineTextAlignment(.leading)
                // Cards mix German and English; corrections in either language spoil the other.
                .plainTyping()
                .focused(focus, equals: here)
                .opacity(editing ? 1 : 0)
                #if os(macOS)
                // Return on a Mac submits a field; here it does what it does on the iPhone:
                // on the front it goes on to the back, on the back it starts a new line.
                .onKeyPress(.return, phases: .down) { press in
                    guard press.modifiers.isEmpty else { return .ignored }
                    if field.isFront {
                        focus.wrappedValue = .back(field.slot)
                    } else {
                        insertNewline(gap)
                    }
                    return .handled
                }
                // Edit → Paste puts a picture on the clipboard onto this side (PasteCommands).
                .focusedValue(\.pasteTarget, PasteTarget(attach: attach))
                #endif
            if !editing {
                MarkdownText(draft.texts[gap])
                    .font(font)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                    .onTapGesture { edit(gap) }
            }
        }
    }

    /// The keyboard to a text, the cursor at its end.
    private func edit(_ gap: Int) {
        picked = nil
        selection = TextSelection(insertionPoint: draft.texts[gap].endIndex)
        focus.wrappedValue = field.at(gap: gap)
        #if os(macOS)
        // A Mac field selects all its text when focused from code; once it has, the cursor
        // goes to the end, or the next key would replace the whole text.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(50))
            guard draft.texts.indices.contains(gap) else { return }
            selection = TextSelection(insertionPoint: draft.texts[gap].endIndex)
        }
        #endif
    }

    private var edits: MediaEdits {
        MediaEdits(
            selected: picked?.field == field ? picked?.id : nil,
            select: { id in
                picked = id.map { PickedPicture(field: field, id: $0) }
                // The keyboard goes, so the picture's bar is in view.
                if id != nil { focus.wrappedValue = nil }
            },
            remove: { id in
                draft.remove(id)
                picked = nil
            },
            setWidth: { id, width in draft.setWidth(id, width) },
            crop: { id, unit, shown in
                picked = nil
                crop(id, unit, shown)
            },
            move: { id, up in
                guard let moved = draft.moving(id, up: up) else { return false }
                withAnimation(.snappy(duration: 0.25)) { draft = moved }
                return true
            },
            canMove: { id, up in draft.moving(id, up: up) != nil })
    }

    /// A line break where the cursor is in a text, replacing what is selected. The selection's
    /// indices are checked against the text first: from an older copy of it they would crash
    /// the app.
    private func insertNewline(_ gap: Int) {
        let text = draft.texts[gap]
        var lower = text.endIndex
        var upper = text.endIndex
        if case let .selection(selected)? = selection?.indices,
           let from = String.Index(selected.lowerBound, within: text),
           let to = String.Index(selected.upperBound, within: text), from <= to {
            lower = from
            upper = to
        }
        let offset = text.distance(from: text.startIndex, to: lower)
        var edited = text
        edited.replaceSubrange(lower..<upper, with: "\n")
        draft.texts[gap] = edited
        selection = TextSelection(insertionPoint: edited.index(edited.startIndex, offsetBy: offset + 1))
    }
}

/// Pictures and sounds handed over by a drop or the clipboard: files by their URL, images by
/// their data.
enum MediaDrop {
    static let types: [UTType] = [.fileURL, .image, .audio, .movie]

    static func load(_ providers: [NSItemProvider], into attach: @escaping (Data) -> Void) {
        for provider in providers {
            if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                _ = provider.loadObject(ofClass: URL.self) { url, _ in
                    guard let url, let data = try? Data(contentsOf: url) else { return }
                    Task { @MainActor in attach(data) }
                }
            } else if let type = [UTType.png, .jpeg, .gif, .tiff, .image, .audio, .movie]
                .first(where: { provider.hasItemConformingToTypeIdentifier($0.identifier) }) {
                provider.loadDataRepresentation(forTypeIdentifier: type.identifier) { data, _ in
                    guard let data else { return }
                    Task { @MainActor in attach(data) }
                }
            }
        }
    }
}
