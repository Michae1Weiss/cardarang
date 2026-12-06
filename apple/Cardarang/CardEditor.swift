// A card on a deck page, edited in place (PRODUCT.md, principle 6). Shaped like the card in a
// session: at least square, the front at the top, the back below it, uncovered. A side shows its
// Markdown until tapped, then its text; its media follow, each removed from its context menu.

import SwiftUI
import UniformTypeIdentifiers

/// Which side of which slot has the keyboard; the deck page moves it with + and ends it with Done.
enum CardField: Hashable {
    case front(UUID)
    case back(UUID)
}

struct CardEditor: View {
    @Bindable var slot: CardSlot
    let focus: FocusState<CardField?>.Binding
    @Binding var picked: PickedPicture?
    @State private var width: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            SideEditor(text: $slot.front, selection: $slot.frontSelection, media: $slot.frontMedia,
                       widths: $slot.frontWidths, placeholder: slot.card == nil ? "New card" : "Front",
                       font: .title2.weight(.semibold), field: .front(slot.id), focus: focus, picked: $picked,
                       fills: false,
                       attach: { data in Task { await slot.attach(data, front: true) } },
                       crop: { id, unit, shown in
                           Task { await slot.crop(id, to: unit, shownWidth: shown, front: true) }
                       })
                .padding(.top, 20)
            Divider().padding(.horizontal, 24)
            SideEditor(text: $slot.back, selection: $slot.backSelection, media: $slot.backMedia,
                       widths: $slot.backWidths, placeholder: "Back", font: .title3,
                       field: .back(slot.id), focus: focus, picked: $picked, fills: true,
                       attach: { data in Task { await slot.attach(data, front: false) } },
                       crop: { id, unit, shown in
                           Task { await slot.crop(id, to: unit, shownWidth: shown, front: false) }
                       })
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
    @Binding var text: String
    @Binding var selection: TextSelection?
    @Binding var media: [String]
    @Binding var widths: [String: UInt32]
    let placeholder: String
    let font: Font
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

    var body: some View {
        let editing = focus.wrappedValue == field || text.isEmpty
        VStack(alignment: .leading, spacing: 12) {
            ZStack {
                // Always laid out, so focusing it from the rendered text keeps the card's height.
                TextField(placeholder, text: $text, selection: $selection, axis: .vertical)
                    .font(font)
                    .textFieldStyle(.plain)
                    .multilineTextAlignment(.leading)
                    // Cards mix German and English; corrections in either language spoil the other.
                    .plainTyping()
                    .focused(focus, equals: field)
                    .opacity(editing ? 1 : 0)
                    #if os(macOS)
                    // Return on a Mac submits a field; here it does what it does on the iPhone:
                    // on the front it goes on to the back, on the back it starts a new line.
                    .onKeyPress(.return, phases: .down) { press in
                        guard press.modifiers.isEmpty else { return .ignored }
                        if case .front = field {
                            if case let .front(id) = field { focus.wrappedValue = .back(id) }
                        } else {
                            insertNewline()
                        }
                        return .handled
                    }
                    // Edit → Paste puts a picture on the clipboard onto this side (PasteCommands).
                    .focusedValue(\.pasteTarget, PasteTarget(attach: attach))
                    #endif
                if !editing {
                    MarkdownText(text)
                        .font(font)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            MediaList(ids: media, widths: widths, edits: edits)
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
        // The whole side, not only its text, takes the tap: the back is mostly empty space. A
        // tap there, or on the text before it is edited, puts the cursor at the end, as a tap
        // below the text does in Notes; a tap in the text being edited places it there.
        .contentShape(.rect)
        .onTapGesture {
            picked = nil
            selection = TextSelection(insertionPoint: text.endIndex)
            focus.wrappedValue = field
            #if os(macOS)
            // A Mac field selects all its text when focused from code; once it has, the cursor
            // goes to the end, or the next key would replace the whole side.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(50))
                selection = TextSelection(insertionPoint: text.endIndex)
            }
            #endif
        }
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
                media.removeAll { $0 == id }
                widths[id] = nil
                picked = nil
            },
            setWidth: { id, width in widths[id] = width },
            crop: { id, unit, shown in
                picked = nil
                crop(id, unit, shown)
            })
    }

    /// A line break where the cursor is, replacing what is selected. The selection's indices
    /// are checked against the text first: from an older copy of it they would crash the app.
    private func insertNewline() {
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
        text = edited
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
