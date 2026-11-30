// The bars that sit on the keyboard, as Reminders and Notes draw them on iOS 26: Liquid Glass
// capsules and circles with a gap to the keys, never a strip across the screen. Search on home
// and formatting on a deck page.

import SwiftUI

/// Search on home: the field and a close button, above the keyboard. Home owns the focus: the
/// field takes it when search starts, not each time home shows again, or the bar rose with the
/// keyboard under a finger reaching for close after coming back from a result.
struct SearchBar: View {
    @Binding var query: String
    let focused: FocusState<Bool>.Binding
    let close: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(.secondary)
                TextField("Search Cards", text: $query)
                    .focused(focused)
                    .submitLabel(.search)
                    // Fronts and backs mix German and English.
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                if !query.isEmpty {
                    Button("Clear", systemImage: "xmark.circle.fill") { query = "" }
                        .labelStyle(.iconOnly)
                        .foregroundStyle(.secondary)
                        .buttonStyle(.plain)
                }
            }
            .font(.body)
            .padding(.horizontal, 16)
            .frame(height: KeyboardBar.height)
            .glassCapsule()

            Button(action: close) {
                Image(systemName: "xmark")
                    .font(.title3.weight(.medium))
                    .foregroundStyle(.primary)
                    .frame(width: KeyboardBar.height - 14, height: KeyboardBar.height - 14)
            }
            .accessibilityLabel("Close Search")
            .modifier(GlassCircleButton())
        }
        .modifier(KeyboardBar())
    }
}

/// Bold, italic, underline, photo and file for the side being written.
struct FormatBar: View {
    let format: (Formatting) -> Void
    let addPhoto: () -> Void
    let addFile: () -> Void

    var body: some View {
        HStack {
            HStack(spacing: 0) {
                ForEach(Formatting.allCases, id: \.self) { style in
                    icon(style.title, style.systemImage) { format(style) }
                        .keyboardShortcut(style.key, modifiers: .command)
                }
            }
            .padding(.horizontal, 6)
            .glassCapsule()
            Spacer()
            HStack(spacing: 0) {
                icon("Add Photo", "photo", action: addPhoto)
                icon("Add File", "paperclip", action: addFile)
            }
            .padding(.horizontal, 6)
            .glassCapsule()
        }
        .buttonStyle(.plain)
        .modifier(KeyboardBar())
    }

    private func icon(_ title: String, _ systemImage: String, action: @escaping () -> Void) -> some View {
        Button(title, systemImage: systemImage, action: action)
            .labelStyle(.iconOnly)
            .font(.title3.weight(.medium))
            .foregroundStyle(.primary)
            .frame(width: 50, height: KeyboardBar.height)
            .contentShape(.rect)
    }
}

/// Where a bar sits: inset from the screen's sides and clear of the keys, as Reminders' search.
struct KeyboardBar: ViewModifier {
    static let height: CGFloat = 46

    func body(content: Content) -> some View {
        content
            .padding(.horizontal, 16)
            .padding(.top, 8)
            .padding(.bottom, 10)
    }
}

/// The system's glass button, round: a button style, so the tap always reaches the action. Glass
/// made interactive around a plain button took the touch on the iPhone and close did nothing.
private struct GlassCircleButton: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 26.0, *) {
            content.buttonStyle(.glass).buttonBorderShape(.circle)
        } else {
            content.buttonStyle(.bordered).buttonBorderShape(.circle)
        }
    }
}

extension View {
    /// Liquid Glass from iOS 26, a material capsule before it. Not interactive: the buttons in
    /// it must get the touches.
    @ViewBuilder
    func glassCapsule() -> some View {
        if #available(iOS 26.0, *) {
            glassEffect(.regular, in: .capsule)
        } else {
            background(.regularMaterial, in: .capsule)
        }
    }
}
