// A side being edited as one text, as in Notes (ADR 0016): its Markdown with each medium as an
// attachment character on a line without text, pictures on one line making a row (ADR 0017).
// Converts that text to and from a `SideDraft` and
// to and from `Clip`, the form a piece of a side takes on the clipboard and in a drag.

import SwiftUI
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
typealias PlatformView = UIView
typealias PlatformFont = UIFont
typealias PlatformColor = UIColor
#else
import AppKit
typealias PlatformView = NSView
typealias PlatformFont = NSFont
typealias PlatformColor = NSColor
#endif

/// The front's look or the back's, in a text view and as rendered Markdown.
enum SideStyle {
    case front, back

    var font: Font { self == .front ? .title2.weight(.semibold) : .title3 }

    var platformFont: PlatformFont {
        .systemFont(ofSize: textStyleFont.pointSize, weight: self == .front ? .semibold : .regular)
    }

    /// The space the text style puts between two lines on top of the font's own height, as
    /// `font` lays out a paragraph; `platformFont` has none.
    var lineSpacing: CGFloat { textStyleFont.leading }

    private var textStyleFont: PlatformFont {
        .preferredFont(forTextStyle: self == .front ? .title2 : .title3)
    }
}

/// The object replacement character an attachment stands on.
let attachmentCharacter: unichar = 0xFFFC

/// A medium in a side's text. Its size follows the medium, the width given to it (ADR 0014) and
/// the room its border takes (ADR 0018); `resizing` replaces that width while a corner is
/// dragged, and it is then left undrawn: the overlay draws it with its frame, in one pass, as the
/// text view would draw it a frame later.
final class PictureAttachment: NSTextAttachment, @unchecked Sendable {
    let mediaID: String
    /// Never changed once in the text: a new width or border is a new attachment (`resized`,
    /// `bordered`).
    let width: UInt32?
    let border: PictureBorder?
    var resizing: CGFloat?
    /// Empty space after it, before the next medium in its row: TextKit leaves kerning out
    /// between attachments.
    var trailing: CGFloat = 0
    private(set) var file: MediaFile?
    /// The decoded file; `image` is NSTextAttachment's own.
    var picture: PlatformImage? {
        didSet { drawn = nil }
    }
    /// The picture as last drawn, at its size and with its space after it, so layout passes do
    /// not draw it again.
    private var drawn: (size: CGSize, trailing: CGFloat, image: PlatformImage)?

    init(id: String, width: UInt32?, border: PictureBorder? = nil, file: MediaFile?) {
        mediaID = id
        self.width = width
        self.border = border
        self.file = file
        super.init(data: nil, ofType: nil)
        // Drawn as an image, so a press on it is the text view's: it selects or lifts it.
        allowsTextAttachmentView = false
    }

    required init?(coder: NSCoder) { nil }

    /// The same medium at another width, decoded already.
    func resized(_ width: UInt32?) -> PictureAttachment {
        let copy = PictureAttachment(id: mediaID, width: width, border: border, file: file)
        copy.picture = picture
        return copy
    }

    /// The same medium with another border, decoded already.
    func bordered(_ border: PictureBorder?) -> PictureAttachment {
        let copy = PictureAttachment(id: mediaID, width: width, border: border, file: file)
        copy.picture = picture
        return copy
    }

    func loaded(_ file: MediaFile) {
        self.file = file
    }

    var isImage: Bool { (file?.media.kind ?? .image) == .image }

    /// Height over width, from the file.
    var aspect: CGFloat {
        guard let media = file?.media else { return 0.75 }
        return CGFloat(media.height ?? 3) / CGFloat(max(media.width ?? 4, 1))
    }

    /// The room its border takes around it; a sound or video has none.
    var room: EdgeInsets { isImage ? BorderArt.room(border) : EdgeInsets() }

    /// The size it takes in a text `available` points wide, its border's room included.
    func size(available: CGFloat) -> CGSize {
        guard let media = file?.media else {
            return CGSize(width: min(available, 120), height: 80)
        }
        switch media.kind {
        case .image:
            let room = room
            let size = PictureLayout.size(of: media, width: resizing ?? width.map(CGFloat.init),
                                          in: available - room.leading - room.trailing)
            return CGSize(width: size.width + room.leading + room.trailing, height: size.height + room.top + room.bottom)
        case .audio:
            return CGSize(width: 96, height: 34)
        case .video:
            return PictureLayout.videoSize(of: media, in: available)
        }
    }

    override func attachmentBounds(for attributes: [NSAttributedString.Key: Any], location: any NSTextLocation,
                                   textContainer: NSTextContainer?, proposedLineFragment: CGRect,
                                   position: CGPoint) -> CGRect {
        var available = proposedLineFragment.width
        if let textContainer, textContainer.size.width > 0 {
            available = textContainer.size.width - 2 * textContainer.lineFragmentPadding
        }
        // On the line's bottom, not its baseline: no gap for the font's descent under it.
        let descent = (attributes[.font] as? PlatformFont)?.descender ?? 0
        let size = size(available: max(available, 1))
        return CGRect(x: 0, y: descent, width: size.width + trailing, height: size.height)
    }

    #if canImport(UIKit)
    override func image(for bounds: CGRect, attributes: [NSAttributedString.Key: Any] = [:],
                        location: any NSTextLocation, textContainer: NSTextContainer?) -> UIImage? {
        if resizing != nil { return UIImage() }
        return drawing(CGSize(width: bounds.width - trailing, height: bounds.height), trailing: trailing)
    }
    #else
    /// Drawn by the text view itself (`SideNSTextView.draw`): an `NSTextView` with TextKit 2
    /// asks an attachment for its image only now and then, and keeps the first one it got.
    func draw(in rect: CGRect) {
        guard resizing == nil else { return }
        drawing(rect.size)?.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1,
                                 respectFlipped: true, hints: nil)
    }
    #endif

    /// The medium in a box of `size`: a picture with round corners and its border, a grey box
    /// until it is decoded; a sound or video as its symbol on grey. `trailing` points of nothing
    /// follow it.
    private func drawing(_ size: CGSize, trailing: CGFloat = 0) -> PlatformImage? {
        guard size.width > 0, size.height > 0 else { return nil }
        if let drawn, drawn.size == size, drawn.trailing == trailing { return drawn.image }
        let symbol = file?.media.kind == .audio ? "speaker.wave.2.fill" : file?.media.kind == .video ? "play.fill" : nil
        let border = isImage ? border : nil
        let box = CGRect(origin: .zero, size: size)
        let rect = BorderArt.pictureRect(border, in: size)
        let radius = BorderArt.cornerRadius(border, height: rect.height)
        let (under, over) = (BorderArt.image(border, .under, box: size), BorderArt.image(border, .over, box: size))
        #if canImport(UIKit)
        let image = UIGraphicsImageRenderer(size: CGSize(width: size.width + trailing, height: size.height)).image { context in
            under?.draw(in: box)
            context.cgContext.saveGState()
            defer {
                context.cgContext.restoreGState()
                over?.draw(in: box)
            }
            let path = UIBezierPath(roundedRect: rect, cornerRadius: radius)
            path.addClip()
            if let picture, symbol == nil {
                picture.draw(in: rect)
            } else {
                UIColor.tertiarySystemFill.setFill()
                path.fill()
                if let symbol, let mark = UIImage(systemName: symbol)?.withTintColor(.secondaryLabel) {
                    let side = min(size.height * 0.5, 22)
                    mark.draw(in: CGRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side))
                }
            }
        }
        #else
        // Flipped, as the border's images are drawn.
        let image = NSImage(size: size, flipped: true) { [picture] _ in
            func draw(_ image: NSImage?, in rect: CGRect) {
                image?.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1, respectFlipped: true, hints: nil)
            }
            draw(under, in: box)
            defer { draw(over, in: box) }
            NSGraphicsContext.saveGraphicsState()
            defer { NSGraphicsContext.restoreGraphicsState() }
            let path = NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius)
            path.addClip()
            if let picture, symbol == nil {
                draw(picture, in: rect)
            } else {
                NSColor.quaternaryLabelColor.setFill()
                path.fill()
                if let symbol, let mark = NSImage(systemSymbolName: symbol, accessibilityDescription: nil) {
                    let side = min(size.height * 0.5, 22)
                    draw(mark, in: NSRect(x: (size.width - side) / 2, y: (size.height - side) / 2, width: side, height: side))
                }
            }
            return true
        }
        #endif
        if picture != nil || symbol != nil { drawn = (size, trailing, image) }
        return image
    }
}

/// A piece of a side copied, cut or dragged: its text and media in order, the media by id, so a
/// picture pasted keeps its width and border.
struct Clip: Codable {
    enum Piece: Codable {
        case text(String)
        /// The border by its name.
        case picture(id: String, width: UInt32?, border: String?)
    }

    var pieces: [Piece] = []

    /// The pasteboard type, inside the app only.
    static let type = "my.w84.cardarang.side-piece"

    init(_ text: NSAttributedString) {
        let string = text.string as NSString
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let picture = value as? PictureAttachment {
                pieces.append(.picture(id: picture.mediaID, width: picture.width, border: picture.border?.name))
            } else {
                let piece = string.substring(with: range).replacingOccurrences(of: "\u{FFFC}", with: "")
                if !piece.isEmpty { pieces.append(.text(piece)) }
            }
        }
    }

    init?(data: Data) {
        guard let decoded = try? JSONDecoder().decode(Clip.self, from: data) else { return nil }
        self = decoded
    }

    var data: Data { (try? JSONEncoder().encode(self)) ?? Data() }

    /// The text alone, for other apps.
    var plain: String {
        pieces.compactMap { if case let .text(text) = $0 { text } else { nil } }.joined()
    }

    var pictures: [String] {
        pieces.compactMap { if case let .picture(id, _, _) = $0 { id } else { nil } }
    }

    func attributed(_ attributes: [NSAttributedString.Key: Any],
                    picture: (SideDraft.Picture) -> NSAttributedString) -> NSAttributedString {
        let result = NSMutableAttributedString()
        for piece in pieces {
            switch piece {
            case let .text(text): result.append(NSAttributedString(string: text, attributes: attributes))
            case let .picture(id, width, border):
                result.append(picture(SideDraft.Picture(id: id, width: width, border: border.flatMap(PictureBorder.init(name:)))))
            }
        }
        return result
    }
}

extension SideDraft {
    /// The draft a side's text holds: the text between two pictures loses the line breaks that
    /// put the pictures on lines of their own, and a picture with nothing between it and the one
    /// before stands beside it.
    init(text: NSAttributedString) {
        self.init(nil)
        let string = text.string as NSString
        var current = ""
        text.enumerateAttribute(.attachment, in: NSRange(location: 0, length: text.length)) { value, range, _ in
            if let picture = value as? PictureAttachment {
                texts[texts.count - 1] = current
                let beside = current.isEmpty && !pictures.isEmpty
                pictures.append(Picture(id: picture.mediaID, width: picture.width, beside: beside, border: picture.border))
                texts.append("")
                current = ""
            } else {
                current += string.substring(with: range).replacingOccurrences(of: "\u{FFFC}", with: "")
            }
        }
        texts[texts.count - 1] = current
        for index in texts.indices {
            if index > 0, texts[index].hasPrefix("\n") { texts[index].removeFirst() }
            if index < texts.count - 1, texts[index].hasSuffix("\n") { texts[index].removeLast() }
        }
    }

    /// The side as one text: each row of pictures on a line of its own, an empty text between
    /// two pictures taking no line.
    func text(_ attributes: [NSAttributedString.Key: Any],
              picture: (Picture) -> NSAttributedString) -> NSAttributedString {
        var lines: [NSMutableAttributedString] = []
        for (gap, text) in texts.enumerated() {
            if !text.isEmpty || pictures.isEmpty {
                lines.append(NSMutableAttributedString(string: text, attributes: attributes))
            }
            guard gap < pictures.count else { continue }
            if pictures[gap].beside, gap > 0, text.isEmpty, let row = lines.last {
                row.append(picture(pictures[gap]))
            } else {
                lines.append(NSMutableAttributedString(attributedString: picture(pictures[gap])))
            }
        }
        let result = NSMutableAttributedString()
        for (index, line) in lines.enumerated() {
            if index > 0 { result.append(NSAttributedString(string: "\n", attributes: attributes)) }
            result.append(line)
        }
        return result
    }
}

/// How big a picture is drawn, on a card and in a side's text.
enum PictureLayout {
    /// At most this tall, so a portrait photo leaves room for the text.
    static let maxHeight: CGFloat = 240
    /// Between two pictures side by side in a row, and between two lines of a row that wraps.
    static let rowSpacing: CGFloat = 8
    static let rowLineSpacing: CGFloat = 12

    /// As Notes and Messages: its own shape, at most its own size in points, the width there is
    /// and `maxHeight`; a width given to it replaces its own size and the height limit.
    static func size(of media: Media, width chosen: CGFloat?, in available: CGFloat) -> CGSize {
        // Two pixels a point, as a Mac screenshot: the same size on every screen, so a card looks
        // alike on iPhone and Mac. The import drops the file's own resolution, if it had one.
        let natural = CGSize(width: CGFloat(media.width ?? 800) / 2, height: CGFloat(media.height ?? 600) / 2)
        guard natural.width > 0, natural.height > 0, available > 0 else { return .zero }
        if let chosen {
            let width = min(chosen, available).rounded()
            return CGSize(width: width, height: (width * natural.height / natural.width).rounded())
        }
        let scale = min(1, available / natural.width, maxHeight / natural.height)
        return CGSize(width: (natural.width * scale).rounded(), height: (natural.height * scale).rounded())
    }

    /// A video's player: its shape, as wide as there is room and at most `maxHeight`.
    static func videoSize(of media: Media, in available: CGFloat) -> CGSize {
        let aspect = CGFloat(media.height ?? 9) / CGFloat(max(media.width ?? 16, 1))
        let height = min(maxHeight, available * aspect).rounded()
        return CGSize(width: (height / max(aspect, 0.01)).rounded(), height: height)
    }
}
