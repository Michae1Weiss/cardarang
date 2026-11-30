// Bytes from Photos or Files made into a medium the core accepts (ADR 0007): PNG, JPEG, GIF,
// WebP, MP3, M4A and MP4 as they are; any other picture (an iPhone photo's HEIC) as a JPEG.

import UIKit

enum MediaImport {
    /// The longest side of a converted photo: sharp on a card, a fraction of the original size.
    static let longestSide: CGFloat = 2048

    /// `nil` when the bytes are neither an accepted format nor a picture iOS can read.
    static func prepared(_ data: Data) -> Data? {
        if accepted(data) { return data }
        guard let image = UIImage(data: data) else { return nil }
        let scale = min(1, longestSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let resized = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            image.draw(in: CGRect(origin: .zero, size: size))
        }
        return resized.jpegData(compressionQuality: 0.85)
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
