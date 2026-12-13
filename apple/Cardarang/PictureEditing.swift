// A picture on a card being edited (ADR 0014), as in Pages: a tap selects it, a corner drags its
// width, a bar under it offers Crop, three sizes, a border (ADR 0018) and Remove. Cropping
// happens in place, the part cut away dimmed, and keeps a new file; the width and border are the
// card's. Drawn over the side's text view, where the text view says the selected picture is.

import SwiftUI

/// The selected picture of a deck page: one at a time, on whichever side.
struct PickedPicture: Equatable {
    let field: CardField
    let id: String
}

extension CGRect {
    static let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
}

extension MediaFile {
    /// A GIF or WebP may move; cropping would keep only its first frame.
    var isAnimatable: Bool { ["image/gif", "image/webp"].contains(media.mime) }
}

/// The frame, handles and bar of the selected picture, over the text view that draws it.
struct PictureOverlay: View {
    let picture: SelectedPicture
    /// The lowest the bar may reach, in the text view's coordinates.
    let barBottom: CGFloat
    let barHidden: Bool
    /// The width while a corner is dragged; `nil` when it is let go.
    let resize: (CGFloat?) -> Void
    let setWidth: (UInt32?) -> Void
    let setBorder: (PictureBorder?) -> Void
    /// The part to keep, in fractions of the picture, and the width it is shown at.
    let crop: (CGRect, CGFloat) -> Void
    let remove: () -> Void
    /// Where the bar and the frame are now, `nil` for what is not shown.
    let pointerZones: (CGRect?, CGRect?) -> Void
    @State private var resizing: CGFloat?
    /// While cropping: the part kept, in fractions of the picture.
    @State private var cropping: CGRect?
    @State private var barSize: CGSize = .zero

    var body: some View {
        // While a corner is dragged the frame takes its size from the drag, as the text view
        // draws the picture in the same pass: waiting for the text view's layout would leave it
        // a step behind the picture.
        let rect = resizing.map { width in
            let width = min(width, picture.limit).rounded()
            return CGRect(origin: picture.rect.origin, size: CGSize(width: width, height: (width * picture.aspect).rounded()))
        } ?? picture.rect
        let barTop = min(rect.maxY + BorderArt.room(picture.border).bottom + 10, barBottom - barSize.height)
        let barShown = !(barHidden || resizing != nil)
        let barFrame = CGRect(origin: CGPoint(x: rect.minX - 10, y: barTop), size: barSize)
        ZStack(alignment: .topLeading) {
            if resizing != nil {
                // The picture itself while it is resized, so it and its frame change together.
                ResizedPicture(image: picture.image, border: picture.border, size: rect.size)
                    .padding(.leading, rect.minX)
                    .padding(.top, rect.minY)
            }
            Group {
                if let cropping {
                    CropFrame(rect: Binding { cropping } set: { self.cropping = $0 }, size: rect.size)
                } else {
                    ResizeFrame(size: rect.size, aspect: picture.aspect, limit: picture.limit,
                                radius: BorderArt.cornerRadius(picture.border, height: rect.height),
                                resizing: $resizing) { width in
                        setWidth(UInt32(width.rounded()))
                    }
                }
            }
            .frame(width: rect.width, height: rect.height)
            // The picture's place for VoiceOver and the UI tests, whose drags start at its corners.
            .accessibilityElement(children: .contain)
            .accessibilityLabel(cropping == nil ? "Selected picture" : "Cropping picture")
            .accessibilityIdentifier(cropping == nil ? "picture.selected" : "picture.cropping")
            .padding(.leading, rect.minX)
            .padding(.top, rect.minY)
            Group {
                if cropping != nil {
                    CropBar {
                        cropping = nil
                    } done: {
                        if let cropping { crop(cropping, rect.width) }
                        cropping = nil
                    }
                } else {
                    PictureBar(width: picture.width, border: picture.border, shown: rect.width, limit: picture.limit,
                               aspect: picture.aspect, canCrop: picture.canCrop, crop: { cropping = .unit },
                               setWidth: setWidth, setBorder: setBorder, remove: remove)
                }
            }
            .onGeometryChange(for: CGSize.self) { $0.size } action: { barSize = $0 }
            // Its round end out in the side's margin, so the text under the bar does not show
            // beside it.
            .offset(x: rect.minX - 10, y: barTop)
            .opacity(barShown ? 1 : 0)
            .animation(.easeOut(duration: 0.15), value: barShown)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: [barShown ? barFrame : nil, cropping == nil ? rect : nil], initial: true) { _, zones in
            pointerZones(zones[0], zones[1])
        }
        .onDisappear { pointerZones(nil, nil) }
        .onChange(of: resizing) { _, width in resize(width) }
        .onChange(of: picture.id) { cropping = nil }
    }
}

/// A picture as the side's text view draws it: its corners round, its border around it, grey
/// until it is decoded.
private struct ResizedPicture: View {
    let image: PlatformImage?
    let border: PictureBorder?
    let size: CGSize

    var body: some View {
        Group {
            if let image {
                #if canImport(UIKit)
                Image(uiImage: image).resizable()
                #else
                Image(nsImage: image).resizable()
                #endif
            } else {
                Color.quietFill
            }
        }
        .frame(width: size.width, height: size.height)
        .clipShape(.rect(cornerRadius: BorderArt.cornerRadius(border, height: size.height), style: pictureCorners))
        .bordered(border, size: size)
        // The border's room out of the picture's place.
        .padding(BorderArt.room(border).outward)
        .allowsHitTesting(false)
    }
}

/// Sizes offered as S, M and L: Small and Medium by the picture's longest side, so a tall
/// one gets smaller too; Large as wide as the side.
enum PictureSize: CaseIterable {
    case small, medium, large

    /// The width that gives this size to a picture `aspect` (height over width) in shape.
    func width(aspect: CGFloat) -> UInt32 {
        if self == .large { return 2000 }
        let side: CGFloat = self == .small ? 120 : 240
        let width = aspect > 1 ? side / aspect : side
        return UInt32(max(width.rounded(), CGFloat(minPictureWidth)))
    }

    var letter: String {
        switch self {
        case .small: "S"
        case .medium: "M"
        case .large: "L"
        }
    }

    var name: String {
        switch self {
        case .small: "Small"
        case .medium: "Medium"
        case .large: "Full Width"
        }
    }
}

/// The outline of a selected picture and a handle on each corner that drags its width; the
/// height follows the picture's shape.
struct ResizeFrame: View {
    let size: CGSize
    /// Height over width.
    let aspect: CGFloat
    /// The width there is.
    let limit: CGFloat
    /// The picture's corners.
    let radius: CGFloat
    @Binding var resizing: CGFloat?
    let commit: (CGFloat) -> Void
    @State private var start: CGFloat?

    var body: some View {
        ZStack {
            // Round as the picture's corners (UIKit draws them continuous, AppKit circular),
            // 3 points out.
            RoundedRectangle(cornerRadius: radius + 3, style: pictureCorners)
                .strokeBorder(.tint, lineWidth: 2.5)
                .padding(-3)
                // A press inside goes to the text, which lifts the picture to move it.
                .allowsHitTesting(false)
            ForEach(Corner.allCases, id: \.self) { corner in
                Handle()
                    .position(corner.inward(CGPoint(x: corner.x * size.width, y: corner.y * size.height)))
                    .gesture(drag(corner))
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private func drag(_ corner: Corner) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { value in
                let from = start ?? size.width
                start = from
                // Outward grows, from any corner; a vertical drag counts by the picture's shape.
                let across = corner.x == 0 ? -value.translation.width : value.translation.width
                let down = (corner.y == 0 ? -value.translation.height : value.translation.height) / max(aspect, 0.01)
                let change = abs(across) >= abs(down) ? across : down
                resizing = min(max(from + change, CGFloat(minPictureWidth)), limit)
            }
            .onEnded { _ in
                if let resizing { commit(resizing) }
                resizing = nil
                start = nil
            }
    }
}

#if canImport(UIKit)
private let pictureCorners = RoundedCornerStyle.continuous
#else
private let pictureCorners = RoundedCornerStyle.circular
#endif

/// The smallest width a picture can be dragged to; the core refuses less.
private let minPictureWidth: UInt32 = 40

private enum Corner: CaseIterable {
    case topLeading, topTrailing, bottomLeading, bottomTrailing

    var x: CGFloat { self == .topLeading || self == .bottomLeading ? 0 : 1 }
    var y: CGFloat { self == .topLeading || self == .topTrailing ? 0 : 1 }

    /// How far a handle's centre sits inside the picture from its corner: a Mac takes no clicks
    /// outside the picture's frame, so the handle is drawn, and caught, inside it.
    static let reach: CGFloat = 10

    func inward(_ point: CGPoint) -> CGPoint {
        CGPoint(x: point.x + (x == 0 ? Self.reach : -Self.reach), y: point.y + (y == 0 ? Self.reach : -Self.reach))
    }
}

/// A round white handle just inside its corner, its touch area larger than it looks and centred
/// on it.
private struct Handle: View {
    var body: some View {
        Circle()
            .fill(.white)
            .overlay(Circle().strokeBorder(.tint, lineWidth: 2))
            .frame(width: 14, height: 14)
            .shadow(color: .black.opacity(0.2), radius: 1.5, y: 0.5)
            .frame(width: 36, height: 36)
            .contentShape(.rect)
    }
}

/// The part kept while cropping: the rest dimmed, a frame to move and corners to pull in.
struct CropFrame: View {
    @Binding var rect: CGRect
    let size: CGSize
    @State private var start: CGRect?

    var body: some View {
        let frame = CGRect(x: rect.minX * size.width, y: rect.minY * size.height,
                           width: rect.width * size.width, height: rect.height * size.height)
        ZStack {
            Path { path in
                path.addRect(CGRect(origin: .zero, size: size))
                path.addRect(frame)
            }
            .fill(.black.opacity(0.5), style: FillStyle(eoFill: true))
            Rectangle()
                .strokeBorder(.white, lineWidth: 2)
                .frame(width: frame.width, height: frame.height)
                .contentShape(.rect)
                .position(x: frame.midX, y: frame.midY)
                .gesture(move)
            ForEach(Corner.allCases, id: \.self) { corner in
                Handle()
                    .position(corner.inward(CGPoint(x: corner.x == 0 ? frame.minX : frame.maxX,
                                                    y: corner.y == 0 ? frame.minY : frame.maxY)))
                    .gesture(pull(corner))
            }
        }
        .frame(width: size.width, height: size.height)
    }

    /// The smallest part kept, in fractions of the picture.
    private let least: CGFloat = 0.1

    private var move: some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { value in
                let from = start ?? rect
                start = from
                var moved = from.offsetBy(dx: value.translation.width / max(size.width, 1),
                                          dy: value.translation.height / max(size.height, 1))
                moved.origin.x = min(max(moved.minX, 0), 1 - moved.width)
                moved.origin.y = min(max(moved.minY, 0), 1 - moved.height)
                rect = moved
            }
            .onEnded { _ in start = nil }
    }

    private func pull(_ corner: Corner) -> some Gesture {
        DragGesture(minimumDistance: 1, coordinateSpace: .global)
            .onChanged { value in
                let from = start ?? rect
                start = from
                let dx = value.translation.width / max(size.width, 1)
                let dy = value.translation.height / max(size.height, 1)
                var minX = from.minX, maxX = from.maxX, minY = from.minY, maxY = from.maxY
                if corner.x == 0 { minX = min(max(minX + dx, 0), maxX - least) } else { maxX = max(min(maxX + dx, 1), minX + least) }
                if corner.y == 0 { minY = min(max(minY + dy, 0), maxY - least) } else { maxY = max(min(maxY + dy, 1), minY + least) }
                rect = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
            }
            .onEnded { _ in start = nil }
    }
}

extension View {
    /// The background of a picture's bars: they lie over the text below the picture, which must
    /// not show through.
    func raisedCapsule() -> some View {
        background {
            Capsule()
                .fill(Color.raisedSurface)
                .shadow(color: .black.opacity(0.22), radius: 8, y: 2)
        }
        .overlay { Capsule().strokeBorder(Color.hairline, lineWidth: 0.5) }
    }
}

/// Under a selected picture: Crop, the three sizes, back to its own size, the border, Remove.
struct PictureBar: View {
    let width: UInt32?
    let border: PictureBorder?
    /// The width it is shown at, and the width there is.
    let shown: CGFloat
    let limit: CGFloat
    /// Height over width.
    let aspect: CGFloat
    let canCrop: Bool
    let crop: () -> Void
    let setWidth: (UInt32?) -> Void
    let setBorder: (PictureBorder?) -> Void
    let remove: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            if canCrop {
                icon("Crop", "crop", action: crop)
                    .keyboardShortcut("k", modifiers: .command)
                separator
            }
            ForEach(PictureSize.allCases, id: \.self) { size in
                let chosen = isChosen(size)
                Button { setWidth(size.width(aspect: aspect)) } label: {
                    Text(size.letter)
                        .font(.subheadline.weight(chosen ? .semibold : .regular))
                        .foregroundStyle(chosen ? Color.accentColor : .primary)
                        .frame(width: 34, height: 30)
                        .background(chosen ? Color.accentColor.opacity(0.15) : .clear, in: .capsule)
                        .contentShape(.capsule)
                }
                    .help(size.name)
                    .accessibilityLabel(size.name)
                    .accessibilityAddTraits(chosen ? .isSelected : [])
            }
            if width != nil {
                icon("Original Size", "arrow.counterclockwise") { setWidth(nil) }
            }
            separator
            borderMenu
            separator
            icon("Remove", "trash", role: .destructive, action: remove)
                .keyboardShortcut(.delete, modifiers: [])
        }
        .buttonStyle(BarButtonStyle())
        .padding(.horizontal, 6)
        .frame(height: 40)
        .raisedCapsule()
    }

    /// One button, the border's symbol, and a menu of the borders.
    private var borderMenu: some View {
        Menu {
            Picker("Border", selection: Binding { border } set: { setBorder($0) }) {
                Text("None").tag(PictureBorder?.none)
                ForEach(PictureBorder.allCases, id: \.self) { border in
                    Label(border.title, systemImage: border.systemImage).tag(PictureBorder?.some(border))
                }
            }
            .pickerStyle(.inline)
            .labelsHidden()
        } label: {
            Label("Border", systemImage: border?.systemImage ?? "square.dashed")
                .labelStyle(.iconOnly)
                .font(.body.weight(.medium))
                .foregroundStyle(border == nil ? Color.primary : Color.accentColor)
                .frame(width: 36, height: 30)
                .contentShape(.capsule)
        }
        .menuStyle(.button)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Border")
    }

    private func isChosen(_ size: PictureSize) -> Bool {
        guard let width else { return false }
        return size == .large ? width >= PictureSize.large.width(aspect: aspect) || shown >= limit - 0.5
            : width == size.width(aspect: aspect)
    }

    private var separator: some View {
        Divider().frame(height: 18).padding(.horizontal, 4)
    }

    private func icon(_ title: String, _ systemImage: String, role: ButtonRole? = nil,
                      action: @escaping () -> Void) -> some View {
        Button(role: role, action: action) {
            Label(title, systemImage: systemImage)
                .labelStyle(.iconOnly)
                .font(.body.weight(.medium))
                .foregroundStyle(role == .destructive ? Color.red : .primary)
                .frame(width: 36, height: 30)
                .contentShape(.capsule)
        }
        .help(title)
    }
}

/// A button of a floating bar: a soft capsule behind it under the pointer, darker while
/// pressed, as the buttons of a Mac toolbar.
struct BarButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        BarButton(configuration: configuration)
    }

    private struct BarButton: View {
        let configuration: Configuration
        @State private var hovering = false

        var body: some View {
            configuration.label
                .background(Color.primary.opacity(configuration.isPressed ? 0.14 : hovering ? 0.07 : 0),
                            in: .capsule)
                .onHover { hovering = $0 }
                .animation(.easeOut(duration: 0.12), value: hovering)
        }
    }
}

/// While cropping: Cancel and Done, Return and Escape on a Mac.
struct CropBar: View {
    let cancel: () -> Void
    let done: () -> Void

    var body: some View {
        HStack(spacing: 2) {
            Button(action: cancel) {
                Text("Cancel").padding(.horizontal, 12).frame(height: 30).contentShape(.capsule)
            }
            .keyboardShortcut(.cancelAction)
            Divider().frame(height: 18)
            Button(action: done) {
                Text("Crop")
                    .fontWeight(.semibold)
                    .foregroundStyle(Color.accentColor)
                    .padding(.horizontal, 12).frame(height: 30).contentShape(.capsule)
            }
            .keyboardShortcut(.defaultAction)
        }
        .buttonStyle(BarButtonStyle())
        .frame(height: 40)
        .padding(.horizontal, 4)
        .raisedCapsule()
    }
}
