// The text view a side is edited in (ADR 0016): a UITextView on the iPhone, an NSTextView on the
// Mac, both TextKit 2. While it exists it is the sole writer of its side's draft. It keeps media
// on lines without text, pictures on one line making a row (ADR 0017), carries them through
// copy, paste and drag as `Clip`s, and
// bridges its first responder to the deck page's focus and its selected picture to `picked`.

import SwiftUI
import UniformTypeIdentifiers
#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

/// What a side editor reads from its text view and asks of it.
@MainActor
@Observable
final class SideTextModel {
    /// The selected picture, while the side has the focus.
    var selection: SelectedPicture?
    /// Set while a piece of the text is dragged: a selected picture's bar would be in the way.
    var dragging = false
    /// Counts layout changes the text cannot show SwiftUI: a picture loaded or resized.
    var version = 0
    @ObservationIgnored weak var editor: SideTextCoordinator?
    /// Where the cursor goes when the side next takes the focus; `nil` keeps it where it was.
    @ObservationIgnored var onFocus: FocusPlace?
}

enum FocusPlace: Equatable {
    case end
    case picture(String)
}

struct SelectedPicture: Equatable {
    let id: String
    /// Where the picture is drawn, in the text view's coordinates, its border's room left out.
    let rect: CGRect
    /// The width there is for the picture, its border's room left out.
    let limit: CGFloat
    /// Height over width.
    let aspect: CGFloat
    let width: UInt32?
    let border: PictureBorder?
    let canCrop: Bool
    /// The decoded picture, which the overlay draws while a corner is dragged.
    let image: PlatformImage?
}

struct SideTextView {
    @Binding var draft: SideDraft
    @Binding var focus: CardField?
    @Binding var picked: PickedPicture?
    let field: CardField
    let style: SideStyle
    let library: Library
    let model: SideTextModel
    /// `model.version`, so SwiftUI measures the text again when it changes.
    let version: Int

    @MainActor func makeCoordinator() -> SideTextCoordinator { SideTextCoordinator(self) }
}

#if canImport(UIKit)
extension SideTextView: UIViewRepresentable {
    func makeUIView(context: Context) -> SideUITextView {
        let view = SideUITextView(usingTextLayoutManager: true)
        context.coordinator.attach(view)
        return view
    }

    func updateUIView(_ view: SideUITextView, context: Context) {
        context.coordinator.update(self)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, uiView: SideUITextView, context: Context) -> CGSize? {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 320
        let fit = uiView.sizeThatFits(CGSize(width: width, height: .greatestFiniteMagnitude))
        return CGSize(width: width, height: ceil(fit.height))
    }
}

final class SideUITextView: UITextView {
    weak var coordinator: SideTextCoordinator?

    override func copy(_ sender: Any?) {
        coordinator?.copySelection()
    }

    override func cut(_ sender: Any?) {
        coordinator?.copySelection()
        coordinator?.deleteSelection()
    }

    override func paste(_ sender: Any?) {
        coordinator?.paste()
    }

    /// A drag out of the text would put the keyboard away and end editing as it starts; the
    /// text stays first responder, to take the drop.
    @discardableResult
    override func resignFirstResponder() -> Bool {
        if isTextDragActive { return false }
        return super.resignFirstResponder()
    }

    override func canPerformAction(_ action: Selector, withSender sender: Any?) -> Bool {
        if action == #selector(paste(_:)) {
            let board = UIPasteboard.general
            return board.hasStrings || board.hasImages || board.contains(pasteboardTypes: [Clip.type])
        }
        // A picture selected is cut, copied or replaced, never looked up; Undo and Redo, from
        // a keyboard's Command-Z, still go back and forth.
        if coordinator?.pictureSelected == true {
            let undo = [Selector(("undo:")), Selector(("redo:"))]
            if undo.contains(action) { return super.canPerformAction(action, withSender: sender) }
            return [#selector(cut(_:)), #selector(copy(_:)), #selector(delete(_:))].contains(action)
        }
        return super.canPerformAction(action, withSender: sender)
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        coordinator?.didLayout()
    }
}

typealias PlatformTextView = SideUITextView
#else
extension SideTextView: NSViewRepresentable {
    func makeNSView(context: Context) -> SideNSTextView {
        let view = SideNSTextView(usingTextLayoutManager: true)
        context.coordinator.attach(view)
        return view
    }

    func updateNSView(_ view: SideNSTextView, context: Context) {
        context.coordinator.update(self)
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: SideNSTextView, context: Context) -> CGSize? {
        let width = proposal.width.flatMap { $0.isFinite ? $0 : nil } ?? 400
        return CGSize(width: width, height: nsView.height(for: width))
    }
}

final class SideNSTextView: NSTextView {
    weak var coordinator: SideTextCoordinator?
    /// Parts of the text view under the picture's bar and handles, and the pointer each shows.
    var pointerZones: [(CGRect, NSCursor)] = [] {
        didSet { window?.invalidateCursorRects(for: self) }
    }

    private func zoneCursor(_ event: NSEvent) -> NSCursor? {
        let point = convert(event.locationInWindow, from: nil)
        return pointerZones.first { $0.0.contains(point) }?.1
    }

    override func resetCursorRects() {
        super.resetCursorRects()
        for (rect, cursor) in pointerZones { addCursorRect(rect, cursor: cursor) }
    }

    override func cursorUpdate(with event: NSEvent) {
        if let cursor = zoneCursor(event) { cursor.set() } else { super.cursorUpdate(with: event) }
    }

    override func mouseMoved(with event: NSEvent) {
        if let cursor = zoneCursor(event) { cursor.set() } else { super.mouseMoved(with: event) }
    }

    /// The height the text takes at `width`, at least one line.
    func height(for width: CGFloat) -> CGFloat {
        guard let layout = textLayoutManager, let container = layout.textContainer else { return 20 }
        if container.size.width != width {
            container.size = CGSize(width: width, height: .greatestFiniteMagnitude)
        }
        layout.ensureLayout(for: layout.documentRange)
        let font = coordinator?.font ?? .systemFont(ofSize: 15)
        let line = ceil(font.ascender - font.descender + font.leading)
        return max(ceil(layout.usageBoundsForTextContainer.maxY), line)
    }

    override func setFrameSize(_ size: NSSize) {
        super.setFrameSize(size)
        if let container = textLayoutManager?.textContainer, container.size.width != size.width {
            container.size = CGSize(width: size.width, height: .greatestFiniteMagnitude)
        }
    }

    override func becomeFirstResponder() -> Bool {
        let became = super.becomeFirstResponder()
        if became { coordinator?.didBegin() }
        return became
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { coordinator?.didEnd() }
        return resigned
    }

    override func layout() {
        super.layout()
        needsDisplay = true
        coordinator?.didLayout()
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        coordinator?.drawPictures(in: dirtyRect)
    }

    /// A click on a picture selects it, and a drag from there moves it, selected before or not:
    /// the text view's own press on a selected picture would select text from it.
    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let coordinator, let range = coordinator.pictureRange(at: point) else {
            super.mouseDown(with: event)
            return
        }
        window?.makeFirstResponder(self)
        if selectedRange() != range { coordinator.select(range) }
        guard let next = window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]),
              next.type == .leftMouseDragged else { return }
        _ = dragSelection(with: next, offset: .zero, slideBack: true)
    }

    /// Starts a drag and returns while it goes on; the drag ends in `draggingSession(_:endedAt:operation:)`.
    override func dragSelection(with event: NSEvent, offset mouseOffset: NSSize, slideBack: Bool) -> Bool {
        coordinator?.dragging(selectedRange())
        return super.dragSelection(with: event, offset: mouseOffset, slideBack: slideBack)
    }

    override func draggingSession(_ session: NSDraggingSession, endedAt screenPoint: NSPoint,
                                  operation: NSDragOperation) {
        super.draggingSession(session, endedAt: screenPoint, operation: operation)
        coordinator?.dragging(nil)
    }

    /// A piece of this text dropped back into it moves through the coordinator, as the text
    /// view's own move would leave out a picture it still holds where the piece came from.
    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        if sender.draggingSource as AnyObject? === self, let coordinator {
            let index = characterIndexForInsertion(at: convert(sender.draggingLocation, from: nil))
            if coordinator.moveDrop(sender.draggingPasteboard, to: index) { return true }
        }
        return super.performDragOperation(sender)
    }

    override var writablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [.init(Clip.type), .string]
    }

    override func writeSelection(to board: NSPasteboard, types: [NSPasteboard.PasteboardType]) -> Bool {
        coordinator?.write(to: board) ?? false
    }

    override var readablePasteboardTypes: [NSPasteboard.PasteboardType] {
        [.init(Clip.type), .fileURL, .string, .png, .tiff]
    }

    override func preferredPasteboardType(from available: [NSPasteboard.PasteboardType],
                                          restrictedToTypesFrom allowed: [NSPasteboard.PasteboardType]?)
        -> NSPasteboard.PasteboardType? {
        SideTextCoordinator.preferred(available)
    }

    override func readSelection(from board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        coordinator?.read(board, type: type) ?? false
    }
}

typealias PlatformTextView = SideNSTextView
#endif

@MainActor
final class SideTextCoordinator: NSObject {
    private var parent: SideTextView
    private(set) weak var textView: PlatformTextView?
    /// The draft the text holds, as last given to the binding or loaded from it.
    private var shown: SideDraft
    /// Set while the coordinator edits the text itself, so its own edits pass unchecked.
    private var applying = false
    /// The selected picture, which shows its frame and bar.
    private var framed: String?
    /// Set while a piece of this text is dropped back into it: the text view puts the piece in
    /// before it takes the original out, so a picture is briefly there twice.
    private var movingWithin = false
    /// What is being dragged out of this text, while it is.
    private var dragSource: NSRange? {
        didSet { parent.model.dragging = dragSource != nil }
    }
    #if !canImport(UIKit)
    /// The text view's selection colours, put aside while a picture is selected.
    private var textHighlight: [NSAttributedString.Key: Any]?
    #endif
    #if canImport(UIKit)
    private var pictureTap: UITapGestureRecognizer?
    private let menu = UIEditMenuInteraction(delegate: nil)
    #endif

    init(_ parent: SideTextView) {
        self.parent = parent
        shown = parent.draft
        super.init()
    }

    private var field: CardField { parent.field }
    private var library: Library { parent.library }
    var font: PlatformFont { parent.style.platformFont }

    // MARK: Attributes

    private var textColor: PlatformColor {
        #if canImport(UIKit)
        .label
        #else
        .labelColor
        #endif
    }

    // The parts of a side as far apart as `SideView` puts them, so a side keeps its layout when
    // it is edited: 12 points between a picture and text, 8 between two paragraphs of text, and
    // the text style's leading between two lines of one. TextKit puts a paragraph's line spacing
    // above every line, its first too, but not above the side's first line: what comes before a
    // paragraph of text gives the leading back, and a row of pictures, 12 points between the
    // lines it wraps into, has the 12 points above it from that alone.

    private var leading: CGFloat { parent.style.lineSpacing }

    private var textStyle: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = leading
        return style
    }

    /// A row of pictures, with text right above it or below it or neither.
    private func pictureStyle(textAbove: Bool, textNext: Bool) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        // Two thirds of a point under text, as measured: the line spacing comes out that much short.
        style.paragraphSpacingBefore = textAbove ? 2.0 / 3 : 0
        style.paragraphSpacing = textNext ? 12 - leading : 0
        style.lineSpacing = PictureLayout.rowLineSpacing
        return style
    }

    /// An empty line between two paragraphs of text.
    private var paragraphGapStyle: NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.minimumLineHeight = 8 - leading
        style.maximumLineHeight = 8 - leading
        return style
    }

    private var attributes: [NSAttributedString.Key: Any] {
        [.font: font, .foregroundColor: textColor, .paragraphStyle: textStyle]
    }

    private func pictureText(_ piece: SideDraft.Picture) -> NSAttributedString {
        let picture = PictureAttachment(id: piece.id, width: piece.width, border: piece.border,
                                        file: library.cachedMediaFile(piece.id))
        let text = NSMutableAttributedString(attachment: picture)
        text.addAttributes([.font: font, .paragraphStyle: pictureStyle(textAbove: true, textNext: true)],
                           range: NSRange(location: 0, length: 1))
        load(picture)
        return text
    }

    // MARK: The text view

    private var storage: NSTextStorage {
        #if canImport(UIKit)
        textView!.textStorage
        #else
        textView!.textStorage!
        #endif
    }

    private var selectedRange: NSRange {
        get {
            #if canImport(UIKit)
            textView?.selectedRange ?? NSRange()
            #else
            textView?.selectedRange() ?? NSRange()
            #endif
        }
        set {
            #if canImport(UIKit)
            textView?.selectedRange = newValue
            #else
            textView?.setSelectedRange(newValue)
            #endif
        }
    }

    private var isFocused: Bool {
        guard let textView else { return false }
        #if canImport(UIKit)
        return textView.isFirstResponder
        #else
        return textView.window?.firstResponder === textView
        #endif
    }

    private var hasMarkedText: Bool {
        #if canImport(UIKit)
        textView?.markedTextRange != nil
        #else
        textView?.hasMarkedText() ?? false
        #endif
    }

    func attach(_ view: PlatformTextView) {
        textView = view
        view.coordinator = self
        #if canImport(UIKit)
        view.backgroundColor = .clear
        view.isScrollEnabled = false
        view.textContainerInset = .zero
        view.textContainer.lineFragmentPadding = 0
        // Cards mix German and English; corrections in either language spoil the other.
        view.autocorrectionType = .no
        view.autocapitalizationType = .none
        view.spellCheckingType = .no
        view.smartQuotesType = .no
        view.smartDashesType = .no
        view.smartInsertDeleteType = .no
        view.inlinePredictionType = .no
        view.returnKeyType = field.isFront ? .next : .default
        view.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        view.delegate = self
        view.textDragDelegate = self
        // Off by default on iPhone; a picture moves through the text by dragging it.
        view.textDragInteraction?.isEnabled = true
        view.textDropDelegate = self
        view.pasteDelegate = self
        view.pasteConfiguration = UIPasteConfiguration(acceptableTypeIdentifiers: [
            Clip.type, UTType.image.identifier, UTType.audio.identifier, UTType.movie.identifier,
            UTType.fileURL.identifier, UTType.plainText.identifier,
        ])
        let tap = UITapGestureRecognizer(target: self, action: #selector(tappedPicture(_:)))
        tap.delegate = self
        view.addGestureRecognizer(tap)
        pictureTap = tap
        view.addInteraction(menu)
        #else
        view.drawsBackground = false
        view.textContainerInset = .zero
        view.textContainer?.lineFragmentPadding = 0
        view.textContainer?.widthTracksTextView = false
        view.isVerticallyResizable = false
        view.isHorizontallyResizable = false
        view.autoresizingMask = []
        view.isRichText = true
        view.importsGraphics = false
        view.usesFontPanel = false
        view.usesRuler = false
        view.allowsUndo = true
        view.isAutomaticSpellingCorrectionEnabled = false
        view.isContinuousSpellCheckingEnabled = false
        view.isGrammarCheckingEnabled = false
        view.isAutomaticQuoteSubstitutionEnabled = false
        view.isAutomaticDashSubstitutionEnabled = false
        view.isAutomaticTextReplacementEnabled = false
        view.isAutomaticLinkDetectionEnabled = false
        view.isAutomaticDataDetectionEnabled = false
        view.inlinePredictionType = .no
        view.delegate = self
        #endif
        parent.model.editor = self
        load(parent.draft)
    }

    func update(_ parent: SideTextView) {
        self.parent = parent
        parent.model.editor = self
        if parent.draft != shown { load(parent.draft) }
        let wanted = parent.focus == field
        if wanted != isFocused {
            // Not during SwiftUI's update: the responder change reports back into its state.
            DispatchQueue.main.async { [weak self] in self?.followFocus() }
        }
    }

    /// The draft as the text: what the side holds when the text view is made, and after a
    /// change from outside it.
    private func load(_ draft: SideDraft) {
        guard textView != nil else { return }
        shown = draft
        let text = draft.text(attributes) { pictureText($0) }
        storage.setAttributedString(text)
        restyle()
        textView?.undoManager?.removeAllActions()
    }

    /// Its file, for its size, and its picture, for its view; the layout follows each.
    private func load(_ picture: PictureAttachment) {
        let id = picture.mediaID
        Task { [weak self] in
            guard let self else { return }
            if picture.file == nil, let file = await library.mediaFile(id), picture.mediaID == id {
                picture.loaded(file)
                invalidate(picture)
            }
            guard picture.isImage, picture.picture == nil, let url = picture.file?.url else { return }
            let image = await PictureDecoder.image(url)
            if picture.mediaID == id {
                picture.picture = image
                invalidate(picture)
            }
        }
    }

    private func followFocus() {
        guard let textView else { return }
        let wanted = parent.focus == field
        guard wanted != isFocused else { return }
        if wanted {
            #if canImport(UIKit)
            guard textView.window != nil else { return }
            textView.becomeFirstResponder()
            #else
            guard let window = textView.window else { return }
            window.makeFirstResponder(textView)
            #endif
            if let place = parent.model.onFocus {
                parent.model.onFocus = nil
                self.place(place)
            }
        } else {
            #if canImport(UIKit)
            textView.resignFirstResponder()
            #else
            if textView.window?.firstResponder === textView { textView.window?.makeFirstResponder(nil) }
            #endif
        }
    }

    /// The cursor to the end, or a picture selected.
    func place(_ place: FocusPlace) {
        switch place {
        case .end:
            selectedRange = NSRange(location: storage.length, length: 0)
            selectionChanged()
        case let .picture(id):
            if let range = range(of: id) { select(range) }
        }
    }

    func didBegin() {
        if parent.focus != field { parent.focus = field }
        selectionChanged()
    }

    func didEnd() {
        if parent.focus == field { parent.focus = nil }
        if parent.picked?.field == field { parent.picked = nil }
        #if canImport(UIKit)
        if textView?.inputView != nil {
            textView?.inputView = nil
        }
        #endif
        framed = nil
        if parent.model.selection != nil { parent.model.selection = nil }
    }

    func didLayout() {
        DispatchQueue.main.async { [weak self] in self?.updateSelection() }
    }

    // MARK: Pictures

    private func picture(at index: Int) -> PictureAttachment? {
        guard index >= 0, index < storage.length else { return nil }
        return storage.attribute(.attachment, at: index, effectiveRange: nil) as? PictureAttachment
    }

    private func isAttachment(_ index: Int, in text: NSAttributedString) -> Bool {
        guard index >= 0, index < text.length else { return false }
        return text.attribute(.attachment, at: index, effectiveRange: nil) != nil
    }

    private func isNewline(_ index: Int, in text: NSAttributedString) -> Bool {
        guard index >= 0, index < text.length else { return false }
        return (text.string as NSString).character(at: index) == 10
    }

    /// A character of text, which a medium may not share a line with.
    private func isText(_ index: Int, in text: NSAttributedString) -> Bool {
        guard index >= 0, index < text.length else { return false }
        return !isNewline(index, in: text) && !isAttachment(index, in: text)
    }

    private func pictures() -> [(NSRange, PictureAttachment)] {
        var found: [(NSRange, PictureAttachment)] = []
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            if let picture = value as? PictureAttachment { found.append((range, picture)) }
        }
        return found
    }

    private func range(of id: String) -> NSRange? {
        pictures().first { $0.1.mediaID == id }?.0
    }

    private func range(of picture: PictureAttachment) -> NSRange? {
        pictures().first { $0.1 === picture }?.0
    }

    private func textRange(_ range: NSRange) -> NSTextRange? {
        guard let content = textView?.textLayoutManager?.textContentManager,
              let start = content.location(content.documentRange.location, offsetBy: range.location),
              let end = content.location(start, offsetBy: range.length)
        else { return nil }
        return NSTextRange(location: start, end: end)
    }

    /// Where a picture is drawn, in the text view's coordinates.
    private func rect(of picture: PictureAttachment, at range: NSRange) -> CGRect? {
        guard let textView, let layout = textView.textLayoutManager, let textRange = textRange(range) else { return nil }
        var found: CGRect?
        layout.enumerateTextSegments(in: textRange, type: .standard, options: []) { _, frame, _, _ in
            found = frame
            return false
        }
        guard let found else { return nil }
        let width = layout.textContainer?.size.width ?? found.width
        let size = picture.size(available: width)
        // On the foot of its line, which a taller picture beside it makes higher than itself.
        return CGRect(origin: CGPoint(x: found.minX, y: found.maxY - size.height), size: size)
    }

    #if !canImport(UIKit)
    func drawPictures(in dirty: CGRect) {
        for (range, picture) in pictures() {
            if let rect = rect(of: picture, at: range), rect.intersects(dirty) { picture.draw(in: rect) }
        }
    }
    #endif

    /// The picture under a point of the text view: images only, sound and video take their own taps.
    func pictureRange(at point: CGPoint) -> NSRange? {
        for (range, picture) in pictures() where picture.isImage {
            if let rect = rect(of: picture, at: range), rect.contains(point) { return range }
        }
        return nil
    }

    var pictureSelected: Bool {
        let range = selectedRange
        return range.length == 1 && picture(at: range.location) != nil
    }

    func select(_ range: NSRange) {
        selectedRange = range
        selectionChanged()
    }

    private func invalidate(_ picture: PictureAttachment) {
        guard let range = range(of: picture), let textRange = textRange(range),
              let layout = textView?.textLayoutManager else { return }
        layout.invalidateLayout(for: textRange)
        #if canImport(UIKit)
        textView?.setNeedsLayout()
        textView?.invalidateIntrinsicContentSize()
        #else
        textView?.needsLayout = true
        textView?.needsDisplay = true
        #endif
        parent.model.version += 1
        // The frame follows at once, not a pass later, or it trails the picture.
        layout.ensureLayout(for: textRange)
        updateSelection()
        didLayout()
    }

    /// Where the selected picture's bar and corners are, in the text view: a Mac shows the
    /// arrow and resize pointers there, not the text's I-beam under them.
    func setPointerZones(bar: CGRect?, frame: CGRect?) {
        #if os(macOS)
        var zones: [(CGRect, NSCursor)] = []
        if let bar { zones.append((bar, .arrow)) }
        if let frame {
            let corners: [(CGFloat, CGFloat, NSCursor.FrameResizePosition)] = [
                (0, 0, .topLeft), (1, 0, .topRight), (0, 1, .bottomLeft), (1, 1, .bottomRight),
            ]
            for (x, y, position) in corners {
                let point = CGPoint(x: frame.minX + x * frame.width + (x == 0 ? 10 : -10),
                                    y: frame.minY + y * frame.height + (y == 0 ? 10 : -10))
                zones.append((CGRect(x: point.x - 11, y: point.y - 11, width: 22, height: 22),
                              .frameResize(position: position, directions: .all)))
            }
        }
        (textView as? SideNSTextView)?.pointerZones = zones
        #endif
    }

    func setResizing(_ id: String, _ width: CGFloat?) {
        guard let picture = pictures().first(where: { $0.1.mediaID == id })?.1 else { return }
        picture.resizing = width
        invalidate(picture)
    }

    func setWidth(_ id: String, _ width: UInt32?) {
        guard let (range, picture) = pictures().first(where: { $0.1.mediaID == id }) else { return }
        // The one put back by Undo is drawn by the text view, as any other.
        picture.resizing = nil
        guard width != picture.width else {
            invalidate(picture)
            return
        }
        replace(range, with: picture.resized(width))
    }

    func setBorder(_ id: String, _ border: PictureBorder?) {
        guard let (range, picture) = pictures().first(where: { $0.1.mediaID == id }), border != picture.border else {
            return
        }
        replace(range, with: picture.bordered(border))
    }

    /// Puts a new file, a cropped picture, in the place of one, with the old one's border.
    func replacePicture(_ id: String, with new: String, width: UInt32?) {
        guard let (range, old) = pictures().first(where: { $0.1.mediaID == id }) else { return }
        let picture = PictureAttachment(id: new, width: width, border: old.border, file: library.cachedMediaFile(new))
        load(picture)
        replace(range, with: picture)
    }

    /// Puts `picture` in the place of the one at `range`, selected, as one step to undo: a new
    /// width, border or crop is an edit of the text, undone and redone as typing is. The attachment
    /// replaced is never changed after, so Undo puts back the picture as it was.
    private func replace(_ range: NSRange, with picture: PictureAttachment) {
        var attributes = storage.attributes(at: range.location, effectiveRange: nil)
        attributes[.attachment] = picture
        perform(range, NSAttributedString(string: "\u{FFFC}", attributes: attributes), select: range)
        invalidate(picture)
    }

    func remove(_ id: String) {
        guard let range = range(of: id) else { return }
        if delete(range) { perform(range, NSAttributedString(), select: NSRange(location: range.location, length: 0)) }
    }

    func insertPicture(_ id: String) {
        insert(pictureText(SideDraft.Picture(id: id)), at: selectedRange)
    }

    func insertMedia(_ data: Data) async {
        guard let id = await library.addMedia(data) else { return }
        insertPicture(id)
    }

    // MARK: Editing

    /// Replaces a range of the text as one step to undo, then selects `select`.
    private func perform(_ range: NSRange, _ replacement: NSAttributedString, select: NSRange) {
        guard let textView else { return }
        applying = true
        defer { applying = false }
        #if canImport(UIKit)
        let old = storage.attributedSubstring(from: range)
        let before = selectedRange
        let replaced = NSRange(location: range.location, length: replacement.length)
        nonisolated(unsafe) let undoText = old
        textView.undoManager?.registerUndo(withTarget: self) { coordinator in
            MainActor.assumeIsolated {
                coordinator.perform(replaced, undoText, select: before)
            }
        }
        textView.inputDelegate?.textWillChange(textView)
        storage.replaceCharacters(in: range, with: replacement)
        selectedRange = select
        textView.inputDelegate?.textDidChange(textView)
        #else
        textView.breakUndoCoalescing()
        if textView.shouldChangeText(in: range, replacementString: replacement.string) {
            storage.replaceCharacters(in: range, with: replacement)
            textView.didChangeText()
        }
        selectedRange = select
        #endif
        didChange()
    }

    /// Whether the text view may make a change as it is; else the coordinator makes it.
    private func shouldChange(_ range: NSRange, _ text: String) -> Bool {
        // Undo puts a removed picture back as its character: not a paste to be cleaned.
        let undoing = (textView?.undoManager?.isUndoing ?? false) || (textView?.undoManager?.isRedoing ?? false)
        if applying || hasMarkedText || undoing { return true }
        if field.isFront, text.contains(where: \.isNewline) {
            // The front is one line: Return goes on to the back, as in a form.
            if text == "\n" || text == "\r" {
                parent.focus = .back(field.slot)
            } else {
                insert(plain: text, at: range)
            }
            return false
        }
        if text.isEmpty { return delete(range) }
        let first = (text as NSString).character(at: 0)
        let last = (text as NSString).character(at: (text as NSString).length - 1)
        let touches = (isAttachment(range.location - 1, in: storage) && first != 10)
            || (isAttachment(range.upperBound, in: storage) && last != 10)
        if touches || text.contains("\u{FFFC}") {
            insert(plain: text, at: range)
            return false
        }
        return true
    }

    private func insert(plain text: String, at range: NSRange) {
        var text = text.replacingOccurrences(of: "\u{FFFC}", with: "").replacingOccurrences(of: "\r\n", with: "\n")
        if field.isFront { text = text.replacingOccurrences(of: "\n", with: " ") }
        insert(NSAttributedString(string: text, attributes: attributes), at: range)
    }

    private func insert(_ clip: Clip, at range: NSRange) {
        insert(clip.attributed(attributes) { pictureText($0) }, at: range)
    }

    /// Inserts text and pictures in place of a range, pictures on lines without text: put next to
    /// a picture, a picture joins its row. A picture the side already has elsewhere is left out,
    /// as the side holds each once.
    private func insert(_ content: NSAttributedString, at range: NSRange) {
        let elsewhere = movingWithin ? []
            : Set(pictures().filter { NSIntersectionRange($0.0, range).length == 0 }.map(\.1.mediaID))
        let piece = NSMutableAttributedString()
        var seen = elsewhere
        content.enumerateAttributes(in: NSRange(location: 0, length: content.length)) { attrs, run, _ in
            if let picture = attrs[.attachment] as? PictureAttachment {
                guard seen.insert(picture.mediaID).inserted else { return }
                piece.append(content.attributedSubstring(from: run))
            } else if attrs[.attachment] == nil {
                var text = (content.string as NSString).substring(with: run).replacingOccurrences(of: "\u{FFFC}", with: "")
                if field.isFront { text = text.replacingOccurrences(of: "\n", with: " ") }
                piece.append(NSAttributedString(string: text, attributes: attributes))
            }
        }
        let newline = NSAttributedString(string: "\n", attributes: attributes)
        var index = 0
        while index < piece.length {
            if isAttachment(index, in: piece) {
                if isText(index - 1, in: piece) {
                    piece.insert(newline, at: index)
                    index += 1
                }
                if isText(index + 1, in: piece) {
                    piece.insert(newline, at: index + 1)
                }
            }
            index += 1
        }
        guard piece.length > 0 else {
            if range.length > 0, delete(range) {
                perform(range, piece, select: NSRange(location: range.location, length: 0))
            }
            return
        }
        // A line break where text would meet a medium.
        if (isAttachment(0, in: piece) && isText(range.location - 1, in: storage))
            || (isText(0, in: piece) && isAttachment(range.location - 1, in: storage)) {
            piece.insert(newline, at: 0)
        }
        var trailing = false
        let last = piece.length - 1
        if (isAttachment(last, in: piece) && isText(range.upperBound, in: storage))
            || (isText(last, in: piece) && isAttachment(range.upperBound, in: storage)) {
            piece.append(newline)
            trailing = true
        }
        let caret = range.location + piece.length - (trailing ? 1 : 0)
        perform(range, piece, select: NSRange(location: caret, length: 0))
    }

    /// Whether the text view may delete a range as it is. A lone picture goes with its line, one
    /// in a row alone; a deletion that would join a picture's line to text selects the picture
    /// instead, or for more than one character leaves a line break. One that joins two lines of
    /// pictures makes them one row.
    private func delete(_ range: NSRange) -> Bool {
        guard range.length > 0 else { return true }
        let length = storage.length
        if range.length == 1, picture(at: range.location) != nil {
            var removed = range
            let inRow = isAttachment(range.location - 1, in: storage) || isAttachment(range.upperBound, in: storage)
            let before = isNewline(range.location - 1, in: storage)
            let after = isNewline(range.upperBound, in: storage)
            // Text above and below keeps the blank line between them: two paragraphs, as the
            // picture made them.
            let textAround = range.location >= 2 && !isAttachment(range.location - 2, in: storage)
                && range.upperBound + 1 < length && !isAttachment(range.upperBound + 1, in: storage)
            if inRow {
                // The row closes up.
            } else if after, !(before && textAround) {
                removed.length += 1
            } else if before, !after {
                removed = NSRange(location: range.location - 1, length: 2)
            }
            perform(removed, NSAttributedString(), select: NSRange(location: removed.location, length: 0))
            return false
        }
        let previous = range.location - 1
        let next = range.upperBound
        let joins = (isAttachment(previous, in: storage) && isText(next, in: storage))
            || (isAttachment(next, in: storage) && isText(previous, in: storage))
        guard joins else { return true }
        if range.length == 1 {
            select(NSRange(location: isAttachment(previous, in: storage) ? previous : next, length: 1))
        } else {
            perform(range, NSAttributedString(string: "\n", attributes: attributes),
                    select: NSRange(location: range.location + 1, length: 0))
        }
        return false
    }

    /// A piece of this text dragged to another place in it: put in there, then taken out where
    /// it was, as one step to undo; a picture moved stays selected.
    private func move(_ source: NSRange, to target: NSRange, content: NSAttributedString) {
        guard NSIntersectionRange(source, target).length == 0,
              !(target.length == 0 && target.location > source.location && target.location < source.upperBound)
        else { return }
        let undo = textView?.undoManager
        undo?.beginUndoGrouping()
        let before = storage.length
        insert(content, at: target)
        var source = source
        if target.location <= source.location { source.location += storage.length - before }
        let moved = Clip(storage.attributedSubstring(from: source))
        if delete(source) {
            perform(source, NSAttributedString(), select: NSRange(location: source.location, length: 0))
        }
        undo?.endUndoGrouping()
        if moved.pieces.count == 1, let id = moved.pictures.first, let range = range(of: id) { select(range) }
    }

    func deleteSelection() {
        let range = selectedRange
        guard range.length > 0 else { return }
        if delete(range) { perform(range, NSAttributedString(), select: NSRange(location: range.location, length: 0)) }
    }

    func format(_ style: Formatting) {
        let range = selectedRange
        if range.length > 0, pictures().contains(where: { NSIntersectionRange($0.0, range).length > 0 }) { return }
        let edit = style.edit(storage.string as NSString, selection: range)
        perform(edit.range, NSAttributedString(string: edit.text, attributes: attributes), select: edit.selection)
    }

    /// After every change: the lines repaired if something slipped through, the draft given to
    /// the binding.
    private func didChange() {
        guard textView != nil else { return }
        let undoing = (textView?.undoManager?.isUndoing ?? false) || (textView?.undoManager?.isRedoing ?? false)
        if !undoing, !applying { repairLines() }
        restyle()
        let draft = SideDraft(text: storage)
        if draft != shown {
            shown = draft
            parent.draft = draft
        }
        selectionChanged()
    }

    /// Every medium on a line without text and on the side once, whatever the change was. Edits
    /// the storage directly, so the steps to undo no longer fit and are dropped.
    private func repairLines() {
        var breaks: [Int] = []
        var removals: [NSRange] = []
        var seen = Set<String>()
        storage.enumerateAttribute(.attachment, in: NSRange(location: 0, length: storage.length)) { value, range, _ in
            guard let value else { return }
            guard let picture = value as? PictureAttachment, range.length == 1,
                  seen.insert(picture.mediaID).inserted else {
                removals.append(range)
                return
            }
            if isText(range.location - 1, in: storage) { breaks.append(range.location) }
            if isText(range.upperBound, in: storage) { breaks.append(range.upperBound) }
        }
        guard !breaks.isEmpty || !removals.isEmpty else { return }
        var selection = selectedRange
        let edits = (breaks.map { ($0, true) } + removals.map { ($0.location, false) }).sorted { $0.0 > $1.0 }
        storage.beginEditing()
        for (location, isBreak) in edits {
            if isBreak {
                storage.insert(NSAttributedString(string: "\n", attributes: attributes), at: location)
                if selection.location > location { selection.location += 1 }
            } else if let range = removals.first(where: { $0.location == location }) {
                storage.deleteCharacters(in: range)
                if selection.location > location { selection.location = max(location, selection.location - range.length) }
            }
        }
        storage.endEditing()
        selectedRange = NSRange(location: min(selection.location, storage.length), length: 0)
        textView?.undoManager?.removeAllActions()
    }

    /// Paragraph styles by what each paragraph is, text or a row of pictures, and the space
    /// between pictures in a row.
    private func restyle() {
        let string = storage.string as NSString
        var changes: [(NSRange, NSParagraphStyle)] = []
        var location = 0
        while location < string.length {
            let paragraph = string.paragraphRange(for: NSRange(location: location, length: 0))
            let style: NSParagraphStyle
            if picture(at: paragraph.location) != nil {
                let above = paragraph.location == 0 ? nil
                    : string.paragraphRange(for: NSRange(location: paragraph.location - 1, length: 0))
                style = pictureStyle(textAbove: above.map { picture(at: $0.location) == nil } ?? false,
                                     textNext: picture(at: paragraph.upperBound) == nil)
            } else if isParagraphGap(paragraph, in: string) {
                style = paragraphGapStyle
            } else {
                style = textStyle
            }
            let current = storage.attribute(.paragraphStyle, at: paragraph.location, effectiveRange: nil) as? NSParagraphStyle
            if current != style { changes.append((paragraph, style)) }
            location = max(paragraph.upperBound, location + 1)
        }
        if !changes.isEmpty {
            storage.beginEditing()
            for (range, style) in changes { storage.addAttribute(.paragraphStyle, value: style, range: range) }
            storage.endEditing()
        }
        // Pictures in a row stand as far apart as `MediaRow` puts them.
        for (range, picture) in pictures() {
            let trailing: CGFloat = isAttachment(range.upperBound, in: storage) ? PictureLayout.rowSpacing : 0
            if picture.trailing != trailing, let textRange = textRange(range) {
                picture.trailing = trailing
                // The text changed with it, so SwiftUI measures it again anyway.
                textView?.textLayoutManager?.invalidateLayout(for: textRange)
            }
        }
    }

    /// An empty line with text right above and below it, which Markdown shows as the space
    /// between two paragraphs.
    private func isParagraphGap(_ paragraph: NSRange, in string: NSString) -> Bool {
        guard paragraph.length == 1, paragraph.location > 0, paragraph.upperBound < string.length else { return false }
        let above = string.paragraphRange(for: NSRange(location: paragraph.location - 1, length: 0))
        let below = string.paragraphRange(for: NSRange(location: paragraph.upperBound, length: 0))
        return above.length > 1 && below.length > 0 && string.character(at: below.location) != 10
            && picture(at: above.location) == nil && picture(at: below.location) == nil
    }

    private func selectionChanged() {
        guard let textView else { return }
        textView.typingAttributes = attributes
        let range = selectedRange
        let selected = isFocused && range.length == 1 ? picture(at: range.location) : nil
        let bar = selected?.isImage == true ? selected?.mediaID : nil
        framed = bar
        if let selected {
            let pick = PickedPicture(field: field, id: selected.mediaID)
            if parent.picked != pick { parent.picked = pick }
        } else if parent.picked?.field == field {
            parent.picked = nil
        }
        #if canImport(UIKit)
        // A selected picture puts the keyboard away, so its bar shows; text brings it back.
        if isFocused, (textView.inputView != nil) != (selected != nil) {
            textView.inputView = selected != nil ? UIView(frame: .zero) : nil
            textView.reloadInputViews()
        }
        // The picture's own frame and corners stand for the selection: the text's handles on
        // its corners would catch a press meant to lift it.
        for case let display as UITextSelectionDisplayInteraction in textView.interactions {
            display.isActivated = selected == nil
        }
        #else
        // The picture's frame stands for the selection: the text's square highlight behind it
        // would show at its round corners.
        if selected != nil, textHighlight == nil {
            textHighlight = textView.selectedTextAttributes
            textView.selectedTextAttributes = [.backgroundColor: NSColor.clear]
        } else if selected == nil, let textHighlight {
            textView.selectedTextAttributes = textHighlight
            self.textHighlight = nil
        }
        #endif
        updateSelection()
    }

    private func updateSelection() {
        var selection: SelectedPicture?
        if let id = framed, isFocused, let (range, picture) = pictures().first(where: { $0.1.mediaID == id }),
           let box = rect(of: picture, at: range) {
            let room = picture.room
            let rect = BorderArt.pictureRect(picture.border, in: box.size).offsetBy(dx: box.minX, dy: box.minY)
            let width = textView?.textLayoutManager?.textContainer?.size.width ?? box.width
            selection = SelectedPicture(
                id: id, rect: rect, limit: width - room.leading - room.trailing, aspect: picture.aspect,
                width: picture.width, border: picture.border, canCrop: !(picture.file?.isAnimatable ?? true),
                image: picture.picture)
        }
        if parent.model.selection != selection { parent.model.selection = selection }
    }

    // MARK: Clipboard

    private func clip(_ range: NSRange) -> Clip {
        Clip(storage.attributedSubstring(from: range))
    }

    /// A lone picture's file, for other apps.
    private func file(of clip: Clip) -> (UTType, Data)? {
        guard clip.pictures.count == 1, clip.plain.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              let file = library.cachedMediaFile(clip.pictures[0]),
              let type = UTType(mimeType: file.media.mime), let data = try? Data(contentsOf: file.url)
        else { return nil }
        return (type, data)
    }

    #if canImport(UIKit)
    func copySelection() {
        let range = selectedRange
        guard range.length > 0 else { return }
        let clip = clip(range)
        var item: [String: Any] = [Clip.type: clip.data]
        if !clip.plain.isEmpty { item[UTType.utf8PlainText.identifier] = clip.plain }
        if let (type, data) = file(of: clip) { item[type.identifier] = data }
        UIPasteboard.general.setItems([item])
    }

    func paste() {
        let board = UIPasteboard.general
        let range = selectedRange
        if let data = board.data(forPasteboardType: Clip.type), let clip = Clip(data: data) {
            insert(clip, at: range)
        } else if board.hasImages || board.itemProviders.contains(where: MediaDrop.isMedia) {
            MediaDrop.load(board.itemProviders) { [weak self] data in
                Task { await self?.insertMedia(data) }
            }
        } else if let text = board.string {
            insert(plain: text, at: range)
        }
    }
    #else
    func write(to board: NSPasteboard) -> Bool {
        let range = selectedRange
        guard range.length > 0 else { return false }
        let clip = clip(range)
        var types: [NSPasteboard.PasteboardType] = [.init(Clip.type), .string]
        let file = file(of: clip)
        if let file { types.append(.init(file.0.identifier)) }
        board.declareTypes(types, owner: nil)
        board.setData(clip.data, forType: .init(Clip.type))
        board.setString(clip.plain, forType: .string)
        if let file { board.setData(file.1, forType: .init(file.0.identifier)) }
        return true
    }

    /// A piece of a side first, then a medium's file, then text; image data only without text,
    /// as text copied with a picture beside it stays text.
    static func preferred(_ available: [NSPasteboard.PasteboardType]) -> NSPasteboard.PasteboardType? {
        let order: [NSPasteboard.PasteboardType] = available.contains(.string)
            ? [.init(Clip.type), .fileURL, .string] : [.init(Clip.type), .fileURL, .png, .tiff]
        return order.first(where: available.contains)
    }

    func dragging(_ range: NSRange?) {
        dragSource = range
    }

    /// Moves what is dragged out of this text to `index` in it, as one undo.
    func moveDrop(_ board: NSPasteboard, to index: Int) -> Bool {
        guard let dragSource, let data = board.data(forType: .init(Clip.type)), let clip = Clip(data: data) else {
            return false
        }
        movingWithin = true
        defer { movingWithin = false }
        move(dragSource, to: NSRange(location: index, length: 0),
             content: clip.attributed(attributes) { pictureText($0) })
        return true
    }

    func read(_ board: NSPasteboard, type: NSPasteboard.PasteboardType) -> Bool {
        let range = selectedRange
        switch type {
        case .init(Clip.type):
            guard let data = board.data(forType: type), let clip = Clip(data: data) else { return false }
            insert(clip, at: range)
        case .fileURL:
            let urls = board.readObjects(forClasses: [NSURL.self], options: [.urlReadingFileURLsOnly: true]) as? [URL] ?? []
            let media = urls.filter { url in
                UTType(filenameExtension: url.pathExtension).map {
                    $0.conforms(to: .image) || $0.conforms(to: .audio) || $0.conforms(to: .movie)
                } ?? false
            }
            guard !media.isEmpty else {
                guard let text = board.string(forType: .string) else { return false }
                insert(plain: text, at: range)
                return true
            }
            for url in media {
                guard let data = try? Data(contentsOf: url) else { continue }
                Task { await insertMedia(data) }
            }
        case .png, .tiff:
            guard let data = board.data(forType: type) else { return false }
            Task { await insertMedia(data) }
        default:
            guard let text = board.string(forType: .string) else { return false }
            insert(plain: text, at: range)
        }
        return true
    }
    #endif
}

#if canImport(UIKit)
extension SideTextCoordinator: UITextViewDelegate {
    func textView(_ textView: UITextView, shouldChangeTextIn range: NSRange, replacementText text: String) -> Bool {
        shouldChange(range, text)
    }

    func textViewDidChange(_ textView: UITextView) {
        didChange()
    }

    func textViewDidChangeSelection(_ textView: UITextView) {
        if !applying { selectionChanged() }
    }

    func textViewDidBeginEditing(_ textView: UITextView) {
        didBegin()
    }

    func textViewDidEndEditing(_ textView: UITextView) {
        didEnd()
    }
}

extension SideTextCoordinator: UIGestureRecognizerDelegate {
    @objc private func tappedPicture(_ tap: UITapGestureRecognizer) {
        guard let textView, let range = pictureRange(at: tap.location(in: textView)) else { return }
        guard isFocused else {
            if let picture = picture(at: range.location) { parent.model.onFocus = .picture(picture.mediaID) }
            parent.focus = field
            return
        }
        guard selectedRange == range else { return select(range) }
        // A second tap: Cut, Copy and Paste for it, as for selected text.
        menu.presentEditMenu(with: UIEditMenuConfiguration(identifier: nil, sourcePoint: tap.location(in: textView)))
    }

    func gestureRecognizerShouldBegin(_ recognizer: UIGestureRecognizer) -> Bool {
        guard recognizer === pictureTap, let textView else { return true }
        return pictureRange(at: recognizer.location(in: textView)) != nil
    }

    /// The text view's own taps wait for the picture tap, which fails at once off a picture.
    func gestureRecognizer(_ recognizer: UIGestureRecognizer,
                           shouldBeRequiredToFailBy other: UIGestureRecognizer) -> Bool {
        recognizer === pictureTap && other is UITapGestureRecognizer
    }
}

extension SideTextCoordinator: UITextDragDelegate, UITextDropDelegate, UITextPasteDelegate {
    func textDraggableView(_ textDraggableView: UIView & UITextDraggable,
                           itemsForDrag dragRequest: UITextDragRequest) -> [UIDragItem] {
        guard let textView else { return dragRequest.suggestedItems }
        let start = textView.offset(from: textView.beginningOfDocument, to: dragRequest.dragRange.start)
        let length = textView.offset(from: dragRequest.dragRange.start, to: dragRequest.dragRange.end)
        dragSource = NSRange(location: start, length: length)
        let clip = clip(NSRange(location: start, length: length))
        let data = clip.data
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: Clip.type, visibility: .ownProcess) { done in
            done(data, nil)
            return nil
        }
        if !clip.plain.isEmpty { provider.registerObject(clip.plain as NSString, visibility: .all) }
        let item = UIDragItem(itemProvider: provider)
        item.localObject = data
        return [item]
    }

    func textDraggableView(_ textDraggableView: UIView & UITextDraggable,
                           dragSessionDidEnd session: UIDragSession, with operation: UIDropOperation) {
        dragSource = nil
        // Dropped on the other side: this one now lets go, as it could not while dragging.
        if parent.focus != field {
            DispatchQueue.main.async { [weak self] in self?.followFocus() }
        }
    }

    func textDroppableView(_ textDroppableView: UIView & UITextDroppable,
                           proposalForDrop drop: UITextDropRequest) -> UITextDropProposal {
        movingWithin = drop.isSameView
        let proposal = UITextDropProposal(operation: drop.isSameView ? .move : .copy)
        // The fast way puts the dragged text in as a string, without its pictures.
        proposal.useFastSameViewOperations = false
        return proposal
    }

    func textDroppableView(_ textDroppableView: UIView & UITextDroppable, dropSessionDidEnd session: UIDropSession) {
        movingWithin = false
    }

    func textPasteConfigurationSupporting(_ supporting: any UITextPasteConfigurationSupporting,
                                          transform item: UITextPasteItem) {
        if let data = item.localObject as? Data, let clip = Clip(data: data) {
            item.setResult(attributedString: clip.attributed(attributes) { pictureText($0) })
            return
        }
        let provider = item.itemProvider
        nonisolated(unsafe) let pasted = item
        if provider.hasItemConformingToTypeIdentifier(Clip.type) {
            provider.loadDataRepresentation(forTypeIdentifier: Clip.type) { data, _ in
                Task { @MainActor [weak self] in
                    guard let self, let data, let clip = Clip(data: data) else { return pasted.setNoResult() }
                    pasted.setResult(attributedString: clip.attributed(attributes) { self.pictureText($0) })
                }
            }
        } else if MediaDrop.isMedia(provider) {
            MediaDrop.load([provider]) { [weak self] data in
                Task { @MainActor in
                    guard let self, let id = await self.library.addMedia(data) else { return pasted.setNoResult() }
                    pasted.setResult(attributedString: self.pictureText(SideDraft.Picture(id: id)))
                }
            }
        } else {
            item.setDefaultResult()
        }
    }

    func textPasteConfigurationSupporting(_ supporting: any UITextPasteConfigurationSupporting,
                                          performPasteOf attributedString: NSAttributedString,
                                          to textRange: UITextRange) -> UITextRange {
        guard let textView else { return textRange }
        let start = textView.offset(from: textView.beginningOfDocument, to: textRange.start)
        let length = textView.offset(from: textRange.start, to: textRange.end)
        let target = NSRange(location: start, length: length)
        if movingWithin, let dragSource {
            // With the fast way off, the text view leaves the original where it was.
            move(dragSource, to: target, content: attributedString)
        } else {
            insert(attributedString, at: target)
        }
        return textView.selectedTextRange ?? textRange
    }
}
#else
extension SideTextCoordinator: NSTextViewDelegate {
    func textView(_ textView: NSTextView, shouldChangeTextIn range: NSRange, replacementString text: String?) -> Bool {
        guard let text else { return true }
        return shouldChange(range, text)
    }

    func textDidChange(_ notification: Notification) {
        // The pictures are drawn by the text view itself, under the text it lays out.
        textView?.needsDisplay = true
        if !applying { didChange() }
    }

    func textViewDidChangeSelection(_ notification: Notification) {
        if !applying { selectionChanged() }
    }

    func textView(_ textView: NSTextView, doCommandBy selector: Selector) -> Bool {
        switch selector {
        case #selector(NSResponder.insertNewline(_:)) where field.isFront,
             #selector(NSResponder.insertTab(_:)) where field.isFront:
            parent.focus = .back(field.slot)
        case #selector(NSResponder.insertBacktab(_:)) where !field.isFront:
            parent.focus = .front(field.slot)
        case #selector(NSResponder.cancelOperation(_:)):
            // Escape ends writing, as a click beside the cards does.
            parent.focus = nil
            parent.picked = nil
        default:
            return false
        }
        return true
    }
}
#endif
