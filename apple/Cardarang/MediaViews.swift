// A side's media under its text (ADR 0007): pictures and animated GIFs at their shape, sound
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
    /// Only while editing: a picture is then selected with a tap, resized and cropped.
    var edits: MediaEdits? = nil

    var body: some View {
        if !ids.isEmpty {
            VStack(alignment: .leading, spacing: 10) {
                ForEach(ids, id: \.self) { id in
                    MediaView(id: id, width: widths[id], edits: edits)
                        .contextMenu {
                            if let edits {
                                Button("Remove", systemImage: "trash", role: .destructive) { edits.remove(id) }
                            }
                        }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private struct MediaView: View {
    let id: String
    let width: UInt32?
    let edits: MediaEdits?
    @Environment(Library.self) private var library
    @State private var file: MediaFile?

    var body: some View {
        Group {
            if let file {
                switch file.media.kind {
                case .image: PictureView(id: id, file: file, width: width, edits: edits)
                case .audio: SoundButton(url: file.url)
                case .video: VideoView(file: file)
                }
            } else {
                Color.clear.frame(height: 32)
            }
        }
        .task(id: id) { file = await library.mediaFile(id) }
    }
}

/// At most this tall, so a portrait photo leaves room for the text.
private let pictureHeight: CGFloat = 240

/// A picture as Notes and Messages show one: its own shape, never cut; at most its own size in
/// points, so a small screenshot is not blown up; at most the width there is and
/// `pictureHeight`, a tall one getting narrower rather than cropped. A width given to it on the
/// card (ADR 0014) replaces its own size and the height limit. The corners round the picture
/// itself: rounding a frame wider than the picture left its right corners square.
private struct PictureView: View {
    let id: String
    let file: MediaFile
    let width: UInt32?
    let edits: MediaEdits?
    @State private var image: PlatformImage?
    @State private var available: CGFloat = 0
    /// While a corner is dragged: the width it makes.
    @State private var resizing: CGFloat?
    /// While cropping: the part kept, in fractions of the picture.
    @State private var cropping: CGRect?

    private var selected: Bool { edits?.selected == id }

    /// Height over width, from the file.
    private var aspect: CGFloat {
        CGFloat(file.media.height ?? 3) / CGFloat(max(file.media.width ?? 4, 1))
    }

    var body: some View {
        let size = shown(in: available)
        VStack(alignment: .leading, spacing: 10) {
            Color.clear
                .frame(maxWidth: .infinity)
                .frame(height: size.height)
                .onGeometryChange(for: CGFloat.self) { $0.size.width } action: { available = $0 }
                .overlay(alignment: .leading) {
                    AnimatedImage(image: image)
                        .frame(width: size.width, height: size.height)
                        .clipShape(.rect(cornerRadius: cropping == nil ? 10 : 0, style: .continuous))
                        .overlay {
                            if cropping != nil {
                                CropFrame(rect: Binding { cropping ?? .unit } set: { cropping = $0 }, size: size)
                            } else if selected {
                                ResizeFrame(size: size, aspect: aspect,
                                            limit: available, resizing: $resizing) { width in
                                    edits?.setWidth(id, UInt32(width.rounded()))
                                }
                            }
                        }
                        .contentShape(.rect)
                        // Only while editing: in a session a tap on the card shows the answer.
                        .gesture(TapGesture().onEnded {
                            guard cropping == nil else { return }
                            edits?.select(selected ? nil : id)
                        }, including: edits == nil ? .none : .all)
                }
            if selected, let edits {
                if let cropping {
                    CropBar {
                        self.cropping = nil
                    } done: {
                        self.cropping = nil
                        edits.crop(id, cropping, size.width)
                    }
                } else {
                    PictureBar(width: width, shown: size.width, limit: available,
                               aspect: aspect, canCrop: !file.isAnimatable,
                               crop: { cropping = .unit },
                               canMoveUp: edits.canMove(id, true), canMoveDown: edits.canMove(id, false),
                               move: { up in _ = edits.move(id, up) },
                               setWidth: { edits.setWidth(id, $0) },
                               remove: { edits.remove(id) })
                }
            }
        }
        .onChange(of: selected) { _, now in if !now { cropping = nil } }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Picture")
        .task(id: file.url) {
            let url = file.url
            image = await Task.detached { Self.decode(url) }.value
        }
    }

    /// The size the picture takes, given the width there is.
    private func shown(in width: CGFloat) -> CGSize {
        // Two pixels a point, as a Mac screenshot: the same size on every screen, so a card looks
        // alike on iPhone and Mac. The import drops the file's own resolution, if it had one.
        let natural = CGSize(width: CGFloat(file.media.width ?? 800) / 2,
                             height: CGFloat(file.media.height ?? 600) / 2)
        guard natural.width > 0, natural.height > 0, width > 0 else { return CGSize(width: 0, height: 0) }
        if let chosen = resizing ?? self.width.map(CGFloat.init) {
            let shownWidth = min(chosen, width).rounded()
            return CGSize(width: shownWidth, height: (shownWidth * natural.height / natural.width).rounded())
        }
        let scale = min(1, width / natural.width, pictureHeight / natural.height)
        return CGSize(width: (natural.width * scale).rounded(), height: (natural.height * scale).rounded())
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
private struct SoundButton: View {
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

private struct VideoView: View {
    let file: MediaFile
    @State private var player: AVPlayer?

    var body: some View {
        let width = CGFloat(file.media.width ?? 16)
        let height = CGFloat(file.media.height ?? 9)
        VideoPlayer(player: player)
            .aspectRatio(width / max(height, 1), contentMode: .fit)
            .frame(maxHeight: pictureHeight, alignment: .leading)
            .clipShape(.rect(cornerRadius: 10, style: .continuous))
            .onAppear { player = AVPlayer(url: file.url) }
            .onDisappear { player?.pause() }
    }
}
