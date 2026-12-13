// One card on a deck page while it is edited: each side's text and pictures as typed, saved to
// the core shortly after typing stops. A blank slot becomes a card once its front has
// text or a medium.

import SwiftUI

@MainActor
@Observable
final class CardSlot: Identifiable {
    let id = UUID()
    /// The stored card; `nil` until the slot's front first has text.
    private(set) var card: Card?
    var front: SideDraft { didSet { scheduleSave() } }
    var back: SideDraft { didSet { scheduleSave() } }
    /// Each side's text view, for the keyboard bar and the media pickers.
    @ObservationIgnored let frontText = SideTextModel()
    @ObservationIgnored let backText = SideTextModel()

    @ObservationIgnored private let library: Library
    @ObservationIgnored private let deck: String
    /// Saves run one after another, so a slot never creates its card twice.
    @ObservationIgnored private var lastSave: Task<Void, Never>?
    @ObservationIgnored private var edits = 0

    init(card: Card?, deck: String, library: Library) {
        self.card = card
        self.deck = deck
        self.library = library
        front = SideDraft(card?.front)
        back = SideDraft(card?.back)
    }

    /// A front without a back: kept, never studied (glossary: draft).
    var isDraft: Bool {
        guard card != nil else { return false }
        return back.isEmpty
    }

    func text(front: Bool) -> SideTextModel { front ? frontText : backText }

    /// Adds a picture or sound, dropped on a side outside editing, at its end.
    func attach(_ data: Data, front: Bool) async {
        guard let id = await library.addMedia(data) else { return }
        if front {
            self.front.append(id)
        } else {
            back.append(id)
        }
    }

    /// Replaces a picture by the part of it inside `unit`, a new file, shown at the scale the
    /// whole one was: `shownWidth` points wide before.
    func crop(_ id: String, to unit: CGRect, shownWidth: CGFloat, front: Bool) async {
        guard let file = await library.mediaFile(id),
              let data = try? Data(contentsOf: file.url),
              let piece = MediaImport.cropped(data, to: unit),
              let new = await library.addMedia(piece)
        else { return }
        let width = UInt32(min(max((shownWidth * unit.width).rounded(), 40), 2000))
        if let editor = text(front: front).editor {
            editor.replacePicture(id, with: new, width: width)
        } else if front {
            self.front.replace(id, with: new, width: width)
        } else {
            back.replace(id, with: new, width: width)
        }
    }

    private func scheduleSave() {
        edits += 1
        let edit = edits
        let previous = lastSave
        lastSave = Task {
            try? await Task.sleep(for: .milliseconds(400))
            await previous?.value
            // A later edit has its own save queued.
            guard edit == edits else { return }
            await store()
        }
    }

    private func store() async {
        let frontSide = front.side
        let backSide = back.side
        let hasFront = !front.isEmpty
        if let card {
            // The core refuses an empty front; deleting a card is its own action.
            guard hasFront, frontSide != card.front || backSide != card.back
            else { return }
            let id = card.id
            if let stored = await library.run({ collection in
                try collection.updateCard(id: id, front: frontSide, back: backSide, now: .current)
                return try collection.card(id: id)
            }) {
                self.card = stored
                // A back written or removed changes what is ready to study.
                await library.refresh()
            }
        } else if hasFront {
            let deck = deck
            self.card = await library.run { collection in
                let id = try collection.addCard(deck: deck, front: frontSide, back: backSide, now: .current)
                return try collection.card(id: id)
            }
            await library.refresh()
        }
    }
}

/// A side being edited: the text before, between and after its pictures, kept as typed until
/// it is saved; the core decides how it is stored (ADR 0015).
struct SideDraft: Equatable {
    struct Picture: Equatable {
        let id: String
        var width: UInt32?
        /// In a row with the picture before it, nothing between them (ADR 0017).
        var beside = false
        var border: PictureBorder?
    }

    /// One more than `pictures`: the text before the first picture, between each two, and after
    /// the last.
    var texts = [""]
    var pictures: [Picture] = []

    init(_ side: Side?) {
        guard let side else { return }
        guard let parts = try? sideParts(side: side) else {
            texts = [side.text]
            return
        }
        for part in parts {
            switch part {
            case let .text(text): texts[texts.count - 1] = text
            case let .picture(id, width, beside, border):
                pictures.append(Picture(id: id, width: width, beside: beside, border: border))
                texts.append("")
            }
        }
    }

    /// As the core stores it: each text trimmed, the empty ones dropped.
    var side: Side {
        var parts: [SidePart] = []
        for (gap, text) in texts.enumerated() {
            parts.append(.text(text: text))
            if gap < pictures.count {
                parts.append(pictures[gap].part)
            }
        }
        return (try? sideFromParts(parts: parts))
            ?? Side(text: texts.joined(separator: "\n\n"), media: pictures.map(\.id))
    }

    var isEmpty: Bool {
        pictures.isEmpty && texts.allSatisfy { $0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    func width(of id: String) -> UInt32? {
        pictures.first { $0.id == id }?.width
    }

    mutating func append(_ id: String) {
        pictures.append(Picture(id: id, width: nil))
        texts.append("")
    }

    mutating func setWidth(_ id: String, _ width: UInt32?) {
        guard let index = pictures.firstIndex(where: { $0.id == id }) else { return }
        pictures[index].width = width
    }

    mutating func replace(_ id: String, with new: String, width: UInt32?) {
        guard let index = pictures.firstIndex(where: { $0.id == id }) else { return }
        pictures[index] = Picture(id: new, width: width, beside: pictures[index].beside, border: pictures[index].border)
    }

    /// The side in order, the texts with nothing in them left out.
    var parts: [SidePart] {
        var parts: [SidePart] = []
        for (gap, text) in texts.enumerated() {
            if !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { parts.append(.text(text: text)) }
            if gap < pictures.count { parts.append(pictures[gap].part) }
        }
        return parts
    }
}

private extension SideDraft.Picture {
    var part: SidePart { .picture(id: id, width: width, beside: beside, border: border) }
}
