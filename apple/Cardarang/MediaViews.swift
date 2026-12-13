// A side's media (ADR 0007): pictures and animated GIFs at their shape, sound
// behind a small play button, video in a player. The same on a deck page and in a session.

import AVKit
import ImageIO
import SwiftUI
#if canImport(UIKit)
import UIKit
typealias PlatformImage = UIImage
#else
import AppKit
typealias PlatformImage = NSImage
#endif

struct MediaList: View {
    let ids: [String]
    /// Widths given to pictures, in points, by media id.
    var widths: [String: UInt32] = [:]
    var borders: [String: PictureBorder] = [:]
    /// What a tap on a picture does; `nil` leaves taps to the card around it.
    var tap: ((String) -> Void)? = nil

    var body: some View {
        if !ids.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(ids, id: \.self) { id in
                    MediaView(id: id, width: widths[id], border: borders[id], tap: tap.map { tap in { tap(id) } })
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Pictures in a row (ADR 0017), as the side's text view lays them out: each at the size it has
/// alone, side by side as far as they fit, their feet on one line, the rest wrapping as words do.
struct MediaRow: View {
    let ids: [String]
    var widths: [String: UInt32] = [:]
    var borders: [String: PictureBorder] = [:]
    var tap: ((String) -> Void)? = nil
    @State private var available: CGFloat = 0

    var body: some View {
        RowLayout(spacing: PictureLayout.rowSpacing, lineSpacing: PictureLayout.rowLineSpacing) {
            ForEach(ids, id: \.self) { id in
                MediaView(id: id, width: widths[id], border: borders[id], tap: tap.map { tap in { tap(id) } },
                          row: available)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
    }
}

/// Lines of views at their own size, each line as high as its tallest, the others on its foot.
private struct RowLayout: Layout {
    let spacing: CGFloat
    let lineSpacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let frames = place(subviews, in: proposal.width ?? .infinity)
        return CGSize(width: proposal.width ?? frames.map(\.maxX).max() ?? 0, height: frames.map(\.maxY).max() ?? 0)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, place(subviews, in: bounds.width)) {
            subview.place(at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                          proposal: ProposedViewSize(frame.size))
        }
    }

    private func place(_ subviews: Subviews, in width: CGFloat) -> [CGRect] {
        var lines: [[CGSize]] = [[]]
        var x: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if !lines[lines.count - 1].isEmpty, x + spacing + size.width > width {
                lines.append([])
                x = 0
            }
            x += (lines[lines.count - 1].isEmpty ? 0 : spacing) + size.width
            lines[lines.count - 1].append(size)
        }
        var frames: [CGRect] = []
        var top: CGFloat = 0
        for line in lines where !line.isEmpty {
            let height = line.map(\.height).max() ?? 0
            var x: CGFloat = 0
            for size in line {
                frames.append(CGRect(x: x, y: top + height - size.height, width: size.width, height: size.height))
                x += size.width + spacing
            }
            top += height + lineSpacing
        }
        return frames
    }
}

private struct MediaView: View {
    let id: String
    let width: UInt32?
    let border: PictureBorder?
    let tap: (() -> Void)?
    /// The width of the row it stands in; `nil` when it stands alone.
    var row: CGFloat? = nil
    @Environment(Library.self) private var library
    @State private var file: MediaFile?

    var body: some View {
        Group {
            if let file {
                switch file.media.kind {
                case .image: PictureView(file: file, width: width, border: border, tap: tap, row: row)
                case .audio: SoundButton(url: file.url).fixedSize()
                case .video:
                    if let row {
                        let size = PictureLayout.videoSize(of: file.media, in: row)
                        VideoView(file: file).frame(width: size.width, height: size.height)
                    } else {
                        VideoView(file: file)
                    }
                }
            } else {
                Color.clear.frame(width: row == nil ? nil : 32, height: 32)
            }
        }
        .task(id: id) { file = await library.mediaFile(id) }
    }
}

/// A picture at the size `PictureLayout` gives it, its border around it. The corners round the
/// picture itself: rounding a frame wider than the picture left its right corners square.
private struct PictureView: View {
    let file: MediaFile
    let width: UInt32?
    let border: PictureBorder?
    let tap: (() -> Void)?
    /// The width of the row it stands in; `nil` when it stands alone and takes the width there is.
    let row: CGFloat?
    @State private var image: PlatformImage?
    @State private var available: CGFloat = 0

    var body: some View {
        let room = BorderArt.room(border)
        let size = PictureLayout.size(of: file.media, width: width.map(CGFloat.init),
                                      in: (row ?? available) - room.leading - room.trailing)
        Group {
            if row != nil {
                picture(size)
            } else {
                Color.clear
                    .frame(maxWidth: .infinity)
                    .frame(height: size.height + room.top + room.bottom)
                    .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
                    .overlay(alignment: .leading) { picture(size) }
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Picture")
        .task(id: file.url) { image = await PictureDecoder.image(file.url) }
    }

    private func picture(_ size: CGSize) -> some View {
        AnimatedImage(image: image)
            .frame(width: size.width, height: size.height)
            .clipShape(.rect(cornerRadius: BorderArt.cornerRadius(border, height: size.height), style: .continuous))
            .bordered(border, size: size)
            .contentShape(.rect)
            // In a session a tap on the card shows the answer.
            .gesture(TapGesture().onEnded { tap?() }, including: tap == nil ? .none : .all)
    }
}

/// Pictures decoded off the main thread, each file once.
enum PictureDecoder {
    @MainActor private static var decoded: [URL: PlatformImage] = [:]

    @MainActor
    static func image(_ url: URL) async -> PlatformImage? {
        if let image = decoded[url] { return image }
        let image = await Task.detached { decode(url) }.value
        decoded[url] = image
        return image
    }

    #if os(macOS)
    /// The picture; an animated one plays in the image view as it is.
    private nonisolated static func decode(_ url: URL) -> PlatformImage? {
        NSImage(contentsOf: url)
    }
    #else
    /// Every frame of a GIF or animated WebP, else the one picture.
    private nonisolated static func decode(_ url: URL) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let count = CGImageSourceGetCount(source)
        guard count > 1 else { return UIImage(contentsOfFile: url.path(percentEncoded: false)) }
        var frames: [UIImage] = []
        var duration = 0.0
        for index in 0..<count {
            guard let frame = CGImageSourceCreateImageAtIndex(source, index, nil) else { continue }
            frames.append(UIImage(cgImage: frame))
            let properties = CGImageSourceCopyPropertiesAtIndex(source, index, nil) as? [CFString: Any]
            let gif = properties?[kCGImagePropertyGIFDictionary] as? [CFString: Any]
            let webp = properties?[kCGImagePropertyWebPDictionary] as? [CFString: Any]
            let delay = (gif?[kCGImagePropertyGIFUnclampedDelayTime] ?? gif?[kCGImagePropertyGIFDelayTime]
                ?? webp?[kCGImagePropertyWebPUnclampedDelayTime] ?? webp?[kCGImagePropertyWebPDelayTime]) as? Double
            duration += max(delay ?? 0.1, 0.02)
        }
        return UIImage.animatedImage(with: frames, duration: duration)
    }
    #endif
}

#if os(macOS)
/// An NSImageView, which plays an animated GIF by itself.
private struct AnimatedImage: NSViewRepresentable {
    let image: NSImage?

    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView()
        view.imageScaling = .scaleProportionallyUpOrDown
        view.animates = true
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) {
        view.image = image
    }
}
#else
/// A UIImageView, the one image view that plays an animated UIImage.
private struct AnimatedImage: UIViewRepresentable {
    let image: UIImage?

    func makeUIView(context: Context) -> UIImageView {
        let view = UIImageView()
        view.contentMode = .scaleAspectFill
        view.clipsToBounds = true
        view.backgroundColor = .tertiarySystemFill
        // SwiftUI sets the size; the picture's own size must not push it.
        view.setContentHuggingPriority(.defaultLow, for: .horizontal)
        view.setContentHuggingPriority(.defaultLow, for: .vertical)
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        return view
    }

    func updateUIView(_ view: UIImageView, context: Context) {
        view.image = image
        view.backgroundColor = image == nil ? .tertiarySystemFill : .clear
    }
}
#endif

/// Plays the sound from the start, or stops it.
struct SoundButton: View {
    let url: URL
    @State private var player: AVAudioPlayer?
    @State private var playing = false

    var body: some View {
        Button {
            playing ? stop() : play()
        } label: {
            HStack(spacing: 6) {
                Image(systemName: playing ? "stop.fill" : "play.fill")
                Text(duration)
                    .monospacedDigit()
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Color.accentColor.opacity(0.14), in: .capsule)
        }
        .buttonStyle(.plain)
        .foregroundStyle(Color.accentColor)
        .accessibilityLabel(playing ? "Stop sound" : "Play sound")
        .onAppear { player = try? AVAudioPlayer(contentsOf: url) }
        .onDisappear { stop() }
    }

    private var duration: String {
        let seconds = Int((player?.duration ?? 0).rounded())
        return String(format: "%d:%02d", seconds / 60, seconds % 60)
    }

    private func play() {
        guard let player else { return }
        #if os(iOS)
        // Heard with the ring switch on silent, as a sound the learner asked for.
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        #endif
        player.currentTime = 0
        player.play()
        playing = true
        let length = player.duration
        Task {
            try? await Task.sleep(for: .seconds(length))
            if player.isPlaying == false { playing = false }
        }
    }

    private func stop() {
        player?.stop()
        playing = false
    }
}

struct VideoView: View {
    let file: MediaFile
    @State private var player: AVPlayer?

    var body: some View {
        let width = CGFloat(file.media.width ?? 16)
        let height = CGFloat(file.media.height ?? 9)
        VideoPlayer(player: player)
            .aspectRatio(width / max(height, 1), contentMode: .fit)
            .frame(maxHeight: PictureLayout.maxHeight, alignment: .leading)
            .clipShape(.rect(cornerRadius: 10, style: .continuous))
            .onAppear { player = AVPlayer(url: file.url) }
            .onDisappear { player?.pause() }
    }
}
