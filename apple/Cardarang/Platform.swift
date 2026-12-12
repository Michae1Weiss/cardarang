// What differs between the iPhone and the Mac app below the views (ADR 0012): ending typing,
// haptics, and colours of grouped pages. Views use these and stay the same on both.

import SwiftUI
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// Ends typing anywhere: what a Done button does in the navigation bar.
@MainActor
func endEditing() {
    #if canImport(UIKit)
    UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
    #else
    NSApp.keyWindow?.makeFirstResponder(nil)
    #endif
}

/// A tap felt in the hand while a card is dragged: on the iPhone only; a Mac has no motor to tap.
@MainActor
struct Haptic {
    #if canImport(UIKit)
    private let generator: UIImpactFeedbackGenerator

    init(heavy: Bool) {
        generator = UIImpactFeedbackGenerator(style: heavy ? .heavy : .medium)
    }

    func prepare() { generator.prepare() }
    func play() { generator.impactOccurred() }
    #else
    init(heavy: Bool) {}

    func prepare() {}
    func play() {}
    #endif
}

extension Color {
    /// The page behind grouped rows and cards.
    static var groupedBackground: Color {
        #if canImport(UIKit)
        Color(.systemGroupedBackground)
        #else
        // As on the iPhone: light grey under white cards, black under dark ones. The window
        // colour equals a card's, and the under-page colour is a heavy mid grey.
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua
                ? .black : NSColor(red: 242 / 255, green: 242 / 255, blue: 247 / 255, alpha: 1)
        })
        #endif
    }

    /// A row or card on a grouped page.
    static var groupedSurface: Color {
        #if canImport(UIKit)
        Color(.secondarySystemGroupedBackground)
        #else
        Color(nsColor: .controlBackgroundColor)
        #endif
    }

    /// A quiet fill: the empty bar of a chart, a pressed pill.
    static var quietFill: Color {
        #if canImport(UIKit)
        Color(.tertiarySystemFill)
        #else
        Color(nsColor: .quaternaryLabelColor)
        #endif
    }

    /// The faint fill of a chart bar with nothing in it.
    static var emptyFill: Color {
        #if canImport(UIKit)
        Color(.systemGray5)
        #else
        Color(nsColor: .quaternaryLabelColor).opacity(0.5)
        #endif
    }

    /// The grey of a new card in the stage bar.
    static var newGray: Color {
        #if canImport(UIKit)
        Color(.systemGray3)
        #else
        Color(nsColor: .tertiaryLabelColor)
        #endif
    }

    /// A bar raised over a card, as a menu is: lighter than the card in the dark, white with a
    /// shadow in the light, never see-through.
    static var raisedSurface: Color {
        #if canImport(UIKit)
        Color(.tertiarySystemBackground)
        #else
        Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.23, alpha: 1) : .white
        })
        #endif
    }

    /// The hairline of a dashed empty card.
    static var hairline: Color {
        #if canImport(UIKit)
        Color(.separator)
        #else
        Color(nsColor: .separatorColor)
        #endif
    }
}

extension ToolbarItemPlacement {
    /// The trailing end of the top bar; the Mac's toolbar.
    static var barTrailing: ToolbarItemPlacement {
        #if os(iOS)
        .topBarTrailing
        #else
        .primaryAction
        #endif
    }

    /// The main action: the bottom corner under the thumb on the iPhone, the toolbar on the Mac.
    static var mainAction: ToolbarItemPlacement {
        #if os(iOS)
        .bottomBar
        #else
        .primaryAction
        #endif
    }
}

extension View {
    /// The bars around home hidden while its search bar is up; the Mac keeps its toolbar.
    func barsHidden(_ hidden: Bool) -> some View {
        #if os(iOS)
        toolbar(hidden ? .hidden : .automatic, for: .navigationBar)
            .toolbar(hidden ? .hidden : .automatic, for: .bottomBar)
        #else
        self
        #endif
    }

    /// Text fields for cards and decks: German and English mixed, so no capitals forced and no
    /// corrections on either platform.
    func plainTyping() -> some View {
        #if canImport(UIKit)
        autocorrectionDisabled().textInputAutocapitalization(.never)
        #else
        autocorrectionDisabled()
        #endif
    }

    /// A title in the bar's own row; the Mac has no large titles.
    func inlineTitle() -> some View {
        #if canImport(UIKit)
        navigationBarTitleDisplayMode(.inline)
        #else
        self
        #endif
    }

    /// A card's width on the Mac, centred in a wide window: square cards would grow with it.
    func readableWidth() -> some View {
        #if os(macOS)
        frame(maxWidth: 560).frame(maxWidth: .infinity)
        #else
        self
        #endif
    }

    /// The large title in the row of the bar's buttons, as Photos and Reminders.
    func inlineLargeTitle() -> some View {
        #if canImport(UIKit)
        toolbarTitleDisplayMode(.inlineLarge)
        #else
        self
        #endif
    }
}
