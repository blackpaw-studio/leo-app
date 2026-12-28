import AppKit
import LeoKit

/// The text being typed onto the image: a system text view over the canvas,
/// so input methods, dictation and the caret are the system's own. The
/// renderer draws the text once it is committed; until then this view draws
/// the same contrasting outline itself.
final class LeoImageAnnotationTextEntry: NSTextView, NSTextViewDelegate {
    var onType: (String) -> Void = { _ in }
    var onEscape: () -> Void = {}
    /// The keyboard went elsewhere.
    var onResign: () -> Void = {}
    /// Its own, so typing never lands in the window's undo stack.
    private let ownUndoManager = UndoManager()
    private var outlineColor = NSColor.white
    /// How wide the outline is next to the font size, as the renderer has it.
    private static let outlineShare: CGFloat = 0.2
    /// Around the text as typed so far, in the superview's coordinates.
    private(set) var textFrame = CGRect.zero

    /// A text view built around its own container doesn't keep its storage alive.
    private let storage = NSTextStorage()

    init() {
        let container = NSTextContainer(size: CGSize(width: 0, height: CGFloat.greatestFiniteMagnitude))
        container.lineFragmentPadding = 0
        container.widthTracksTextView = true
        let layout = NSLayoutManager()
        layout.addTextContainer(container)
        storage.addLayoutManager(layout)
        super.init(frame: .zero, textContainer: container)
        delegate = self
        drawsBackground = false
        isRichText = false
        importsGraphics = false
        allowsUndo = true
        textContainerInset = .zero
        isVerticallyResizable = false
        isAutomaticQuoteSubstitutionEnabled = false
        isAutomaticDashSubstitutionEnabled = false
        isAutomaticTextReplacementEnabled = false
        isContinuousSpellCheckingEnabled = false
        setAccessibilityLabel("Text on the Image")
    }

    required init?(coder: NSCoder) { nil }

    /// Puts the view where the renderer will draw the same text, which moves
    /// away from an edge as it grows.
    func show(_ entry: ImageAnnotationEditing.TextEntry, pixelSize: CGSize, viewport: ImageAnnotationViewport) {
        guard pixelSize.width > 0, pixelSize.height > 0 else { return }
        let scale = viewport.imageRect.width / pixelSize.width
        let fontSize = ImageAnnotationRenderer.fontSize(for: pixelSize)
        if string != entry.text, !hasMarkedText() { string = entry.text }
        style(font: Self.font(size: fontSize, scale: max(scale, 0.01)), color: entry.color)

        let mark = ImageMark(id: UUID(), color: entry.color, shape: .text(entry.text, at: entry.origin))
        let block = ImageAnnotationRenderer.bounds(of: mark, pixelSize: pixelSize)
        let origin = viewport.view(block.origin)
        let bottom = viewport.view(CGPoint(x: block.maxX, y: block.maxY)).y
        let right = viewport.view(CGPoint(x: block.maxX, y: block.maxY)).x
        // The block has half the outline's width on every side, and so has the view.
        let pad = Self.outlineShare / 2 * fontSize * scale
        if textContainerInset.width != pad { textContainerInset = CGSize(width: pad, height: pad) }
        frame = CGRect(
            x: origin.x, y: origin.y,
            width: ImageAnnotationRenderer.textWrapWidth(for: pixelSize) * scale + 2 * pad, height: bottom - origin.y)
        textFrame = CGRect(x: origin.x, y: origin.y, width: max(right - origin.x, fontSize * scale), height: bottom - origin.y)
        needsDisplay = true
    }

    /// The outline goes under the text and everything the text view draws.
    override func drawBackground(in rect: NSRect) {
        super.drawBackground(in: rect)
        guard storage.length > 0 else { return }
        let outline = NSMutableAttributedString(attributedString: storage)
        // Positive: a stroke only, as a percentage of the font size.
        outline.addAttributes(
            [.strokeColor: outlineColor, .strokeWidth: Self.outlineShare * 100], range: NSRange(location: 0, length: outline.length))
        outline.draw(
            with: bounds.insetBy(dx: textContainerInset.width, dy: textContainerInset.height),
            options: [.usesLineFragmentOrigin, .usesFontLeading])
    }

    /// The full-size font shrunk, not a smaller font: the system font spaces
    /// small sizes wider, so the text would not match what is committed.
    private static func font(size: CGFloat, scale: CGFloat) -> NSFont {
        let full = NSFont.boldSystemFont(ofSize: size)
        return NSFont(descriptor: full.fontDescriptor, textTransform: AffineTransform(scale: scale)) ?? .boldSystemFont(ofSize: size * scale)
    }

    private func style(font newFont: NSFont, color: ImageAnnotationColor) {
        let fill = NSColor(cgColor: color.cgColor) ?? .systemRed
        guard font != newFont || textColor != fill else { return }
        outlineColor = NSColor(cgColor: color.outlineColor) ?? .white
        let attributes: [NSAttributedString.Key: Any] = [.font: newFont, .foregroundColor: fill]
        font = newFont
        textColor = fill
        storage.addAttributes(attributes, range: NSRange(location: 0, length: storage.length))
        typingAttributes = attributes
        markedTextAttributes = attributes.merging([.underlineStyle: NSUnderlineStyle.single.rawValue]) { $1 }
    }

    /// Text an input method is still composing counts as typed. AppKit sends
    /// no change for it, and Send or a tool may be pressed before it is done.
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
        onType(self.string)
    }

    /// Ends what an input method is still composing, as typed so far.
    func finishComposing() {
        guard hasMarkedText() else { return }
        unmarkText()
        inputContext?.discardMarkedText()
    }

    // MARK: Keyboard

    /// While an input method is composing, Escape is its own.
    override func cancelOperation(_ sender: Any?) {
        guard !hasMarkedText() else { return }
        onEscape()
    }

    /// Tab leaves the text rather than adding a tab to it.
    override func insertTab(_ sender: Any?) { window?.selectKeyView(following: self) }
    override func insertBacktab(_ sender: Any?) { window?.selectKeyView(preceding: self) }

    /// A text view has no undo action of its own, so without these the
    /// canvas would answer and drop the whole text.
    @objc func undo(_ sender: Any?) {
        if !hasMarkedText() { ownUndoManager.undo() }
    }

    @objc func redo(_ sender: Any?) {
        if !hasMarkedText() { ownUndoManager.redo() }
    }

    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)): !hasMarkedText() && ownUndoManager.canUndo
        case #selector(redo(_:)): !hasMarkedText() && ownUndoManager.canRedo
        default: super.validateMenuItem(item)
        }
    }

    override func resignFirstResponder() -> Bool {
        let resigns = super.resignFirstResponder()
        if resigns { onResign() }
        return resigns
    }

    // MARK: Delegate

    func textDidChange(_ notification: Notification) { onType(string) }

    func undoManager(for view: NSTextView) -> UndoManager? { ownUndoManager }
}
