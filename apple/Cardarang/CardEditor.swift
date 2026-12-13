// A card on a deck page, edited in place (PRODUCT.md, principle 6). Shaped like the card in a
// session: at least square, the front at the top, the back below it, uncovered. Each side is one
// text with its pictures on lines of their own, as in Notes (ADR 0016); outside editing it shows
// as Markdown.

import SwiftUI
import UniformTypeIdentifiers

/// Which side of which slot has the keyboard. The deck page moves it with + and ends it with Done.
enum CardField: Hashable {
    case front(UUID)
    case back(UUID)

    var slot: UUID {
        switch self {
        case let .front(id), let .back(id): id
        }
    }

    var isFront: Bool {
        if case .front = self { true } else { false }
    }
}

struct CardEditor: View {
    @Bindable var slot: CardSlot
    @Binding var focus: CardField?
    @Binding var picked: PickedPicture?
    @State private var width: CGFloat = 0

    var body: some View {
        VStack(spacing: 0) {
            SideEditor(draft: $slot.front, model: slot.frontText,
                       placeholder: slot.card == nil ? "New card" : "Front", style: .front,
                       field: .front(slot.id), focus: $focus, picked: $picked, fills: false,
                       attach: { data in Task { await slot.attach(data, front: true) } },
                       crop: { id, unit, shown in
                           Task { await slot.crop(id, to: unit, shownWidth: shown, front: true) }
                       })
                .padding(.top, 20)
            Divider().padding(.horizontal, 24)
            SideEditor(draft: $slot.back, model: slot.backText, placeholder: "Back", style: .back,
                       field: .back(slot.id), focus: $focus, picked: $picked, fills: true,
                       attach: { data in Task { await slot.attach(data, front: false) } },
                       crop: { id, unit, shown in
                           Task { await slot.crop(id, to: unit, shownWidth: shown, front: false) }
                       })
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
    let model: SideTextModel
    let placeholder: String
    let style: SideStyle
    let field: CardField
    @Binding var focus: CardField?
    @Binding var picked: PickedPicture?
    /// The back takes the card's remaining height, its text at the top, growing down; the front
    /// only its text's height.
    let fills: Bool
    /// A picture or sound dropped on the side outside editing.
    let attach: (Data) -> Void
    let crop: (String, CGRect, CGFloat) -> Void
    @Environment(Library.self) private var library
    @State private var dropping = false
    @State private var textHeight: CGFloat = 0

    /// The text view shows while the side has the focus, and while it is empty, for its
    /// placeholder; else the side's Markdown, laid over it.
    private var editing: Bool { focus == field || draft.isEmpty }

    var body: some View {
        ZStack(alignment: .topLeading) {
            // Always laid out, so focusing it from the rendered side keeps the card's height.
            SideTextView(draft: $draft, focus: $focus, picked: $picked, field: field, style: style,
                         library: library, model: model, version: model.version)
                .opacity(editing ? 1 : 0)
                .overlay(alignment: .topLeading) {
                    if draft.isEmpty {
                        Text(placeholder)
                            .font(style.font)
                            .foregroundStyle(.tertiary)
                            .allowsHitTesting(false)
                    }
                }
                .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { textHeight = $0 }
                .overlay(alignment: .topLeading) {
                    if picked?.field == field, let selection = model.selection, selection.id == picked?.id {
                        // The bar under the picture as far as the side's own bottom margin
                        // goes, over the picture's foot where it ends the side: selecting a
                        // picture moves nothing.
                        PictureOverlay(picture: selection, barBottom: textHeight + 18 - 6, barHidden: model.dragging,
                                       resize: { model.editor?.setResizing(selection.id, $0) },
                                       setWidth: { model.editor?.setWidth(selection.id, $0) },
                                       setBorder: { model.editor?.setBorder(selection.id, $0) },
                                       crop: { unit, shown in crop(selection.id, unit, shown) },
                                       remove: { model.editor?.remove(selection.id) },
                                       pointerZones: { model.editor?.setPointerZones(bar: $0, frame: $1) })
                    }
                }
            if !editing {
                SideView(parts: draft.parts, font: style.font, tapPicture: { edit(.picture($0)) })
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
                    .onTapGesture { edit(.end) }
                    // Files from Finder and screenshot thumbnails dragged onto the side; while
                    // editing, the text view takes them where they are dropped.
                    .onDrop(of: MediaDrop.types, isTargeted: $dropping) { providers in
                        MediaDrop.load(providers, into: attach)
                        return true
                    }
            }
        }
        .padding(.horizontal, 24)
        .padding(.vertical, 18)
        .frame(maxWidth: .infinity, maxHeight: fills ? .infinity : nil, alignment: .topLeading)
        // The whole side, not only its text, takes the tap: the back is mostly empty space. A
        // tap beside the text puts the cursor at its end, as a tap below the text does in Notes.
        .contentShape(.rect)
        .onTapGesture { edit(.end) }
        .overlay {
            if dropping {
                RoundedRectangle(cornerRadius: 16, style: .continuous)
                    .strokeBorder(.tint, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
                    .padding(6)
            }
        }
    }

    private func edit(_ place: FocusPlace) {
        if focus == field, let editor = model.editor {
            editor.place(place)
        } else {
            model.onFocus = place
            focus = field
        }
    }
}

/// Pictures and sounds handed over by a drop or the clipboard: files by their URL, images by
/// their data.
enum MediaDrop {
    static let types: [UTType] = [.fileURL, .image, .audio, .movie]

    /// A picture, sound or video, or a file of one.
    static func isMedia(_ provider: NSItemProvider) -> Bool {
        provider.hasItemConformingToTypeIdentifier(UTType.image.identifier)
            || provider.hasItemConformingToTypeIdentifier(UTType.audio.identifier)
            || provider.hasItemConformingToTypeIdentifier(UTType.movie.identifier)
    }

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
