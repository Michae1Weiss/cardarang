// Bold, italic and underline while typing: the selection wrapped in the Markdown the core reads
// (ADR 0007), or unwrapped when it already is. From the keyboard bar and Cmd+B / Cmd+I / Cmd+U.

import Foundation
import SwiftUI

enum Formatting: CaseIterable {
    case bold, italic, underline

    var markers: (open: String, close: String) {
        switch self {
        case .bold: ("**", "**")
        case .italic: ("*", "*")
        case .underline: ("<u>", "</u>")
        }
    }

    var title: String {
        switch self {
        case .bold: "Bold"
        case .italic: "Italic"
        case .underline: "Underline"
        }
    }

    var systemImage: String {
        switch self {
        case .bold: "bold"
        case .italic: "italic"
        case .underline: "underline"
        }
    }

    var key: KeyEquivalent {
        switch self {
        case .bold: "b"
        case .italic: "i"
        case .underline: "u"
        }
    }

    /// The edit that wraps the selection, or puts the markers at the cursor with the cursor
    /// between them; with the markers already around the selection, the edit that removes them.
    /// Ranges in UTF-16 units, as the text views count.
    func edit(_ text: NSString, selection: NSRange) -> (range: NSRange, text: String, selection: NSRange) {
        let (open, close) = markers
        let selected = text.substring(with: selection)
        let before = text.substring(to: selection.location)
        let after = text.substring(from: selection.upperBound)
        let opening = (open as NSString).length
        // `*` inside `**` is bold, not italic: only a lone `*` counts as italic's marker.
        let wrapped = before.hasSuffix(open) && after.hasPrefix(close)
            && !(self == .italic && before.hasSuffix("**") && after.hasPrefix("**"))
        if wrapped {
            let range = NSRange(location: selection.location - opening,
                                length: selection.length + opening + (close as NSString).length)
            return (range, selected, NSRange(location: range.location, length: selection.length))
        }
        return (selection, open + selected + close, NSRange(location: selection.location + opening, length: selection.length))
    }
}
