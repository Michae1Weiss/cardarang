// Bytes from Photos or Files made into a medium the core accepts (ADR 0007): PNG, JPEG, GIF,
// WebP, MP3, M4A and MP4 as they are; any other picture (an iPhone photo's HEIC) as a JPEG.

import Foundation
import ImageIO
import UniformTypeIdentifiers

enum MediaImport {
    /// The longest side of a converted photo: sharp on a card, a fraction of the original size.
    static let longestSide: CGFloat = 2048

    /// `nil` when the bytes are neither an accepted format nor a picture the system can read.
    /// ImageIO rather than UIImage, so the iPhone and the Mac convert alike.
    static func prepared(_ data: Data) -> Data? {
        if accepted(data) { return data }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: longestSide,
              ] as CFDictionary)
        else { return nil }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// The part of a picture inside `unit` (fractions of its upright width and height) as a new
    /// file: PNG stays PNG, anything else becomes JPEG. `nil` when it is no picture.
    static func cropped(_ data: Data, to unit: CGRect) -> Data? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = properties[kCGImagePropertyPixelWidth] as? Int,
              let height = properties[kCGImagePropertyPixelHeight] as? Int,
              // Full size and turned upright, as it is shown.
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                  kCGImageSourceCreateThumbnailFromImageAlways: true,
                  kCGImageSourceCreateThumbnailWithTransform: true,
                  kCGImageSourceThumbnailMaxPixelSize: max(width, height),
              ] as CFDictionary)
        else { return nil }
        let bounds = CGRect(x: 0, y: 0, width: image.width, height: image.height)
        let rect = CGRect(x: unit.minX * bounds.width, y: unit.minY * bounds.height,
                          width: unit.width * bounds.width, height: unit.height * bounds.height)
            .integral.intersection(bounds)
        guard !rect.isEmpty, let piece = image.cropping(to: rect) else { return nil }
        let png = (CGImageSourceGetType(source) as String?) == UTType.png.identifier
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output, (png ? UTType.png : UTType.jpeg).identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(destination, piece, [kCGImageDestinationLossyCompressionQuality: 0.9] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { return nil }
        return output as Data
    }

    /// The formats the core recognises by their first bytes.
    private static func accepted(_ data: Data) -> Bool {
        let head = [UInt8](data.prefix(12))
        func starts(_ bytes: [UInt8], at offset: Int = 0) -> Bool {
            head.count >= offset + bytes.count && Array(head[offset..<offset + bytes.count]) == bytes
        }
        return starts([0x89, 0x50, 0x4E, 0x47])            // PNG
            || starts([0xFF, 0xD8, 0xFF])                  // JPEG
            || starts(Array("GIF8".utf8))                  // GIF
            || (starts(Array("RIFF".utf8)) && starts(Array("WEBP".utf8), at: 8))
            || starts(Array("ID3".utf8)) || starts([0xFF, 0xFB]) || starts([0xFF, 0xF3])  // MP3
            || (starts(Array("ftyp".utf8), at: 4) && !isHEIF(head))  // M4A, MP4
    }

    private static func isHEIF(_ head: [UInt8]) -> Bool {
        guard head.count >= 12 else { return false }
        let brand = String(decoding: head[8..<12], as: UTF8.self)
        return ["heic", "heix", "heif", "mif1", "msf1", "hevc", "avif"].contains(brand)
    }
}
