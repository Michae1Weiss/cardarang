// The Mac's menu bar commands that the views cannot give themselves (ADR 0012). Paste: a text
// field pastes only text, so a screenshot copied to the clipboard went nowhere; with a card's
// side focused, a picture or sound on the clipboard goes onto that side instead.

#if os(macOS)
import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Where a pasted picture goes: the card side being typed in.
struct PasteTarget {
    let attach: (Data) -> Void
}

extension FocusedValues {
    @Entry var pasteTarget: PasteTarget?
}

struct PasteCommands: Commands {
    @FocusedValue(\.pasteTarget) private var target

    var body: some Commands {
        CommandGroup(replacing: .pasteboard) {
            Button("Cut") { send(#selector(NSText.cut(_:))) }
                .keyboardShortcut("x")
            Button("Copy") { send(#selector(NSText.copy(_:))) }
                .keyboardShortcut("c")
            Button("Paste") {
                if let target, let data = Self.medium() {
                    target.attach(data)
                } else {
                    send(#selector(NSText.paste(_:)))
                }
            }
            .keyboardShortcut("v")
            Button("Select All") { send(#selector(NSText.selectAll(_:))) }
                .keyboardShortcut("a")
        }
    }

    private func send(_ action: Selector) {
        NSApp.sendAction(action, to: nil, from: nil)
    }

    /// A picture or sound on the clipboard: a copied file of that kind, or image data with no
    /// text beside it (a screenshot); text, even with a picture, stays text.
    private static func medium() -> Data? {
        let board = NSPasteboard.general
        if let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL],
           let url = urls.first,
           let type = UTType(filenameExtension: url.pathExtension),
           type.conforms(to: .image) || type.conforms(to: .audio) || type.conforms(to: .movie) {
            return try? Data(contentsOf: url)
        }
        guard board.string(forType: .string) == nil else { return nil }
        return board.data(forType: .png) ?? board.data(forType: .tiff)
    }
}
#endif
