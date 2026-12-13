// A picture's border (ADR 0018): a shadow, an outline or a white frame around it. The room a
// border takes is part of the picture's size on the side. The rendered side and the side's text
// view draw the border from the same images, so that both look alike to the pixel.

import SwiftUI

extension PictureBorder: CaseIterable {
    public static var allCases: [PictureBorder] { [.shadow, .outline, .frame] }

    /// As the core stores it; the clipboard carries it by this name.
    var name: String {
        switch self {
        case .shadow: "shadow"
        case .outline: "outline"
        case .frame: "frame"
        }
    }

    init?(name: String) {
        guard let border = Self.allCases.first(where: { $0.name == name }) else { return nil }
        self = border
    }

    var title: String {
        switch self {
        case .shadow: "Shadow"
        case .outline: "Outline"
        case .frame: "Frame"
        }
    }

    var systemImage: String {
        switch self {
        case .shadow: "square.filled.on.square"
        case .outline: "square"
        case .frame: "photo.artframe"
        }
    }
}

/// How a border is drawn around a picture, in points.
enum BorderArt {
    /// The room around the picture: the shadow's blur and offset, the frame's white mat.
    static func room(_ border: PictureBorder?) -> EdgeInsets {
        switch border {
        case nil, .outline: EdgeInsets()
        case .shadow: EdgeInsets(top: 3, leading: 5, bottom: 7, trailing: 5)
        case .frame:
            EdgeInsets(top: mat + 1, leading: mat + 2, bottom: mat + 3, trailing: mat + 2)
        }
    }

    /// The picture's own corners: a print's are nearly square.
    static func cornerRadius(_ border: PictureBorder?, height: CGFloat) -> CGFloat {
        border == .frame ? 2 : min(10, height / 2)
    }

    /// The picture's rectangle in a box of its size and the border's room.
    static func pictureRect(_ border: PictureBorder?, in box: CGSize) -> CGRect {
        let room = room(border)
        return CGRect(x: room.leading, y: room.top, width: box.width - room.leading - room.trailing,
                      height: box.height - room.top - room.bottom)
    }

    /// The white around a framed picture.
    private static let mat: CGFloat = 6

    enum Layer { case under, over }

    /// The part of the border drawn under the picture or over it, in a box of `size`; `nil`
    /// where there is none.
    static func image(_ border: PictureBorder?, _ layer: Layer, box size: CGSize) -> PlatformImage? {
        guard let border, size.width > 0, size.height > 0 else { return nil }
        let wanted = (layer == .under) != (border == .outline)
        guard wanted else { return nil }
        let key = "\(border.name) \(layer) \(size.width) \(size.height)" as NSString
        if let image = drawn.object(forKey: key) { return image }
        #if canImport(UIKit)
        // The renderer's own space is in points, y down, and so are a shadow's offset and blur.
        let image = UIGraphicsImageRenderer(size: size).image { context in
            draw(border, in: context.cgContext, box: size, shadow: 1)
        }
        #else
        // Drawn once into pixels: an NSImage drawn on demand draws its shadow again wherever it
        // goes, pointing up or down with the place it is drawn in.
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        guard let bitmap = NSBitmapImageRep(
            bitmapDataPlanes: nil, pixelsWide: Int((size.width * scale).rounded(.up)),
            pixelsHigh: Int((size.height * scale).rounded(.up)), bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true,
            isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
            let graphics = NSGraphicsContext(bitmapImageRep: bitmap)
        else { return nil }
        bitmap.size = size
        let context = graphics.cgContext
        context.translateBy(x: 0, y: CGFloat(bitmap.pixelsHigh))
        context.scaleBy(x: scale, y: -scale)
        // The bitmap's own space is in pixels, y up.
        draw(border, in: context, box: size, shadow: -scale)
        let image = NSImage(size: size)
        image.addRepresentation(bitmap)
        #endif
        drawn.setObject(image, forKey: key)
        return image
    }

    /// Safe from any thread: an attachment draws wherever its text view asks it to.
    nonisolated(unsafe) private static let drawn = NSCache<NSString, PlatformImage>()

    /// In a context whose y grows downwards: the shadow under the picture, the frame's mat, or
    /// the outline over it. A shadow is measured in the context's own space, which a transform
    /// does not change: `shadow` is a point down in that space.
    private static func draw(_ border: PictureBorder, in context: CGContext, box: CGSize, shadow down: CGFloat) {
        let picture = pictureRect(border, in: box)
        let radius = cornerRadius(border, height: picture.height)
        let scale = abs(down)
        switch border {
        case .shadow:
            // Only around the picture: one with clear parts shows the page through them.
            let path = rounded(picture, radius)
            context.addRect(CGRect(origin: .zero, size: box))
            context.addPath(path)
            context.clip(using: .evenOdd)
            context.setShadow(offset: CGSize(width: 0, height: 2 * down), blur: 5 * scale,
                              color: CGColor(gray: 0, alpha: 0.3))
            context.addPath(path)
            context.setFillColor(gray: 0, alpha: 1)
            context.fillPath()
        case .outline:
            context.addPath(rounded(picture.insetBy(dx: 0.5, dy: 0.5), max(radius - 0.5, 0)))
            context.setStrokeColor(gray: 0.5, alpha: 0.45)
            context.setLineWidth(1)
            context.strokePath()
        case .frame:
            let mat = picture.insetBy(dx: -Self.mat, dy: -Self.mat)
            context.setShadow(offset: CGSize(width: 0, height: down), blur: 2 * scale,
                              color: CGColor(gray: 0, alpha: 0.25))
            context.addPath(rounded(mat, 4))
            context.setFillColor(gray: 1, alpha: 1)
            context.fillPath()
        }
    }

    private static func rounded(_ rect: CGRect, _ radius: CGFloat) -> CGPath {
        #if canImport(UIKit)
        // Continuous corners, as UIKit and SwiftUI round the picture.
        UIBezierPath(roundedRect: rect, cornerRadius: radius).cgPath
        #else
        CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        #endif
    }
}

extension EdgeInsets {
    /// The same insets the other way: a padding by them takes the room away again.
    var outward: EdgeInsets { EdgeInsets(top: -top, leading: -leading, bottom: -bottom, trailing: -trailing) }
}

extension View {
    /// A picture of `size` with its border around it: the room, and what is drawn under and over.
    func bordered(_ border: PictureBorder?, size: CGSize) -> some View {
        let room = BorderArt.room(border)
        let box = CGSize(width: size.width + room.leading + room.trailing, height: size.height + room.top + room.bottom)
        return padding(room)
            .background { BorderImage(image: BorderArt.image(border, .under, box: box)) }
            .overlay { BorderImage(image: BorderArt.image(border, .over, box: box)) }
    }
}

private struct BorderImage: View {
    let image: PlatformImage?

    var body: some View {
        if let image {
            #if canImport(UIKit)
            Image(uiImage: image).allowsHitTesting(false)
            #else
            Image(nsImage: image).allowsHitTesting(false)
            #endif
        }
    }
}
