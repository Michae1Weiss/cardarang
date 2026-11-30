// Bold, italic and underline while typing: the selection wrapped in the Markdown the core reads
// (ADR 0007), or unwrapped when it already is. From the keyboard bar and Cmd+B / Cmd+I / Cmd+U.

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

    /// Wraps the selected text, or inserts the markers at the cursor and puts it between them;
    /// with the markers already around the selection, removes them.
    func apply(to text: inout String, selection: inout TextSelection?) {
        let (open, close) = markers
        var range = text.endIndex..<text.endIndex
        if case let .selection(selected) = selection?.indices {
            range = selected
        }
        let lower = text.distance(from: text.startIndex, to: range.lowerBound)
        let length = text.distance(from: range.lowerBound, to: range.upperBound)
        let before = text[..<range.lowerBound]
        let after = text[range.upperBound...]
        // `*` inside `**` is bold, not italic: only a lone `*` counts as italic's marker.
        let wrapped = before.hasSuffix(open) && after.hasPrefix(close)
            && !(self == .italic && before.hasSuffix("**") && after.hasPrefix("**"))
        if wrapped {
            text.removeSubrange(range.upperBound..<text.index(range.upperBound, offsetBy: close.count))
            text.removeSubrange(text.index(range.lowerBound, offsetBy: -open.count)..<range.lowerBound)
            select(lower - open.count, length, in: text, selection: &selection)
        } else {
            text.insert(contentsOf: close, at: range.upperBound)
            text.insert(contentsOf: open, at: range.lowerBound)
            select(lower + open.count, length, in: text, selection: &selection)
        }
    }

    private func select(_ offset: Int, _ length: Int, in text: String, selection: inout TextSelection?) {
        let start = text.index(text.startIndex, offsetBy: offset)
        selection = TextSelection(range: start..<text.index(start, offsetBy: length))
    }
}
