import AppKit
import LeoKit

/// One side of a side-by-side diff: an engine view of the side's buffer (its
/// own view stack, so its projection is its own), with a gutter of line
/// numbers and +/− markers. Lines never wrap and every row is `lineHeight`
/// tall, so equal rows on the two sides give equal heights.
@MainActor
final class LeoDiffSide {
    /// Room past the longest line, so a few typed characters don't clip.
    static let widthSlack: CGFloat = 120

    let side: LeoSideBySideLayout.Side
    let buffer: LeoEditorBuffer
    let scrollView: NSScrollView
    let textView: LeoEditorTextView
    let gutter: LeoEditorGutterView
    /// The gutter and the scroll view side by side.
    let container = LeoDiffSideContainer()
    let lineHeight: CGFloat
    private let decorator: LeoDiffSideDecorator
    private let markers: LeoDiffMarkerLane
    private let palette: LeoDiffPalette
    private var padOverlayIDs: Set<String> = []
    private var scrollerStyleObservation: NSKeyValueObservation?
    /// A line's own intra-line fill, where the side doesn't decide it.
    var fillForLine: ((Int) -> NSColor)? {
        get { decorator.fillForLine }
        set { decorator.fillForLine = newValue }
    }
    /// The number VoiceOver reads for a line of this view's text.
    var displayNumber: (Int) -> Int = { $0 + 1 }
    /// The changed lines' VoiceOver elements on screen, by line, kept until
    /// the diff is laid out again: VoiceOver keeps its place on an element.
    private var lineElements: [Int: NSAccessibilityElement] = [:]

    var stack: LeoEditorViewStack { textView.viewStack! }

    /// - Parameter numberLanes: the number columns, when the view's lines aren't
    ///   the text's own (the inline diff numbers its lines per version).
    /// - Parameter syntaxDecorator: colours the view draws instead of the buffer's own.
    /// - Parameter palette: the line bands' colours and what VoiceOver calls
    ///   them (the merge view's are the agent's and yours, not removed and added).
    init(side: LeoSideBySideLayout.Side, buffer: LeoEditorBuffer, isEditable: Bool, numberLanes: [any LeoGutterLane]? = nil,
         syntaxDecorator: (any LeoParagraphDecorator)? = nil, palette: LeoDiffPalette = .diff) {
        self.side = side
        self.buffer = buffer
        self.palette = palette
        let font = buffer.theme.font
        lineHeight = ceil(font.ascender - font.descender + font.leading)
        (scrollView, textView) = buffer.makeViewStack()
        decorator = LeoDiffSideDecorator(lineHeight: lineHeight, tokenFill: LeoDiffColors.tokenFill(side))
        let markers = LeoDiffMarkerLane(side: side)
        self.markers = markers
        let band = LeoDiffBandLane(palette: palette)
        // The empty line after a final newline is no line of either version.
        let gutter = LeoEditorGutterView(
            scrollView: scrollView, textView: textView,
            rowSource: LeoTextKit2GutterRowSource(textView: textView, numbersTrailingEmptyLine: false),
            lanes: { numbers, _ in [band] + (numberLanes ?? [numbers]) + (palette.showsMarkers ? [markers] : []) })
        self.gutter = gutter
        band.gutterWidth = { [weak gutter] in gutter?.bounds.width ?? 0 }
        let stack = stack
        decorator.lineIndex = { [weak buffer] in buffer?.lineIndex ?? LeoLineIndex("") }
        // The pin first: the projection keeps the style it finds and adds its gaps.
        stack.decorations.setViewDecorators([decorator] + (syntaxDecorator.map { [$0] } ?? []) + [stack.projectionDelegate])
        stack.projectionDelegate.style.addedFill = palette.fill(.added)
        stack.projectionDelegate.style.removedFill = palette.fill(.removed)
        markers.styles = { [weak stack] in stack?.lineStyles ?? .none }
        band.styles = markers.styles
        configure(isEditable: isEditable)
        layOutContainer()
        container.gutterWidth = { [weak gutter] in gutter?.bounds.width ?? 0 }
        container.changedLines = { [weak self] in self?.changedLineElements() ?? [] }
    }

    private func configure(isEditable: Bool) {
        textView.isEditable = isEditable
        // The owner sizes the document (`size(document:)`); nothing resizes it to the text.
        textView.isHorizontallyResizable = false
        textView.isVerticallyResizable = false
        textView.autoresizingMask = []
        textView.textContainer?.widthTracksTextView = false
        // Set before the first layout, so no scroller draws for a frame it
        // no longer has. The sides scroll together: one vertical scroller
        // (the new side's) drives both.
        scrollView.hasHorizontalScroller = true
        scrollView.hasVerticalScroller = side == .new
        // A scroller style change (the style settling just after launch, a
        // mouse plugged in, the setting changed) swaps in new scrollers, and
        // AppKit lays a scroller's track and knob out only when a knob value
        // changes. The old side's horizontal knob keeps its value (no vertical
        // scroller narrows its clip), so it would stay where the replaced
        // scroller drew it.
        scrollerStyleObservation = scrollView.observe(\.scrollerStyle) { scrollView, _ in
            MainActor.assumeIsolated {
                for scroller in [scrollView.horizontalScroller, scrollView.verticalScroller] { scroller?.layOutKnobAgain() }
            }
        }
        // No automatic insets: AppKit insets one side's clip (window corners,
        // safe areas) and not the other, and the two then scroll different
        // distances. Both sides keep the same, explicit, zero insets.
        scrollView.automaticallyAdjustsContentInsets = false
        scrollView.contentInsets = NSEdgeInsetsZero
        scrollView.contentView.automaticallyAdjustsContentInsets = false
        scrollView.contentView.contentInsets = NSEdgeInsetsZero
        scrollView.horizontalScrollElasticity = .none
        textView.setAccessibilityLabel(side == .old ? "Old version" : "New version")
    }

    private func layOutContainer() {
        for view in [gutter, scrollView] {
            view.translatesAutoresizingMaskIntoConstraints = false
            container.addSubview(view)
        }
        NSLayoutConstraint.activate([
            gutter.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            gutter.topAnchor.constraint(equalTo: container.topAnchor),
            gutter.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            scrollView.leadingAnchor.constraint(equalTo: gutter.trailingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: container.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: container.bottomAnchor),
        ])
    }

    /// Shows the side's projection, line bands and intra-line changes. Only
    /// lines that display differently are regenerated.
    func show(_ projection: LeoTextProjection, styles: LeoLineStyles, tokens: [Int: LeoDiffLineTokens], anchorLine: Int? = nil) {
        let changedTokens = decorator.setTokens(tokens)
        for line in changedTokens { stack.refresh(buffer.lineIndex.characterRange(ofLines: line..<(line + 1))) }
        stack.apply(projection, lineStyles: styles, anchorLine: anchorLine)
        lineElements = [:]
        updatePadOverlays(projection)
        gutter.needsDisplay = true
    }

    /// Hatches the rows this side has no line on.
    private func updatePadOverlays(_ projection: LeoTextProjection) {
        let pads = Set(projection.gaps.map(\.id).filter { $0.hasPrefix("pad-") })
        for id in padOverlayIDs.subtracting(pads) { stack.setOverlay(nil, forGap: id) }
        for id in pads.subtracting(padOverlayIDs) { stack.setOverlay(LeoDiffPadView(), forGap: id) }
        padOverlayIDs = pads
    }

    /// The width a line of `length` characters needs, with room to spare.
    func contentWidth(forLongestLine length: Int) -> CGFloat {
        let advance = ("0" as NSString).size(withAttributes: [.font: buffer.theme.font]).width
        return ceil(CGFloat(length) * advance) + Self.widthSlack
    }

    /// The document is exactly `size` (both sides get the same one, so they
    /// scroll the same distance on both axes), and its text container as wide
    /// as the document: lines clip rather than wrap. The frame is set, not
    /// grown through minSize: AppKit clamps a text view's minSize to its clip
    /// view, and TextKit 2's usage bounds only cover the laid-out viewport.
    func size(document size: NSSize) {
        let insetWidth = 2 * textView.textContainerInset.width
        textView.textContainer?.size = NSSize(width: max(size.width - insetWidth, 0), height: CGFloat.greatestFiniteMagnitude)
        if textView.frame.size != size { textView.setFrameSize(size) }
    }

    /// The height of the horizontal scroller's row at the bottom; 0 while it's hidden.
    var horizontalScrollerHeight: CGFloat {
        guard scrollView.hasHorizontalScroller, let scroller = scrollView.horizontalScroller, !scroller.isHidden else { return 0 }
        return scroller.frame.height
    }

    /// The y of `line`'s text in the text view, laid out first so it is exact.
    func textTop(ofLine line: Int) -> CGFloat? {
        guard let layoutManager = textView.textLayoutManager, let content = layoutManager.textContentManager,
              let start = buffer.lineIndex.range(ofLine: line)?.lowerBound,
              let location = content.location(layoutManager.documentRange.location, offsetBy: start) else { return nil }
        layoutManager.ensureLayout(for: NSTextRange(location: location))
        guard let fragment = layoutManager.textLayoutFragment(for: location) else { return nil }
        let inFragment = fragment.textLineFragments.first?.typographicBounds.minY ?? 0
        return fragment.layoutFragmentFrame.minY + inFragment + textView.textContainerOrigin.y
    }

    /// The y of `line`'s text below the top of the visible area.
    func offsetFromTop(ofLine line: Int) -> CGFloat? {
        guard let top = textTop(ofLine: line) else { return nil }
        let clip = scrollView.contentView
        return textView.convert(NSPoint(x: 0, y: top), to: clip).y - clip.bounds.minY
    }

    /// The line whose row is at `point` (in the container's coordinates), among the lines in view.
    func line(atContainerPoint point: NSPoint) -> Int? {
        viewportLines?.first { line in
            rowFrame(ofLine: line, in: container).map { $0.minY <= point.y && point.y < $0.maxY } ?? false
        }
    }

    /// The frame of `line`'s row in `view`'s coordinates, if it is in view.
    func rowFrame(ofLine line: Int, in view: NSView) -> NSRect? {
        guard viewportLines?.contains(line) == true, let top = textTop(ofLine: line) else { return nil }
        return textView.convert(NSRect(x: 0, y: top, width: textView.bounds.width, height: lineHeight), to: view)
    }

    /// The lines in TextKit's viewport, hidden ones included (nil before layout).
    var viewportLines: ClosedRange<Int>? {
        guard let layoutManager = textView.textLayoutManager, let content = layoutManager.textContentManager,
              let viewport = layoutManager.textViewportLayoutController.viewportRange else { return nil }
        let document = layoutManager.documentRange.location
        let first = buffer.lineIndex.line(at: content.offset(from: document, to: viewport.location))
        let last = buffer.lineIndex.line(at: content.offset(from: document, to: viewport.endLocation))
        return first...max(first, last)
    }

    /// Scrolls to `origin`, kept inside the document, and lays out what comes into view.
    func scroll(to origin: NSPoint) {
        let clip = scrollView.contentView
        let target = clip.constrainBoundsRect(NSRect(origin: origin, size: clip.bounds.size)).origin
        guard clip.bounds.origin != target else { return }
        clip.scroll(to: target)
        scrollView.reflectScrolledClipView(clip)
        layOutViewport()
    }

    /// Lays out what is in view now.
    func layOutViewport() {
        textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
    }

    /// VoiceOver's view of the changed lines on screen: "Line 12, <text>",
    /// valued "Removed" or "Added", over the line's row.
    private func changedLineElements() -> [NSAccessibilityElement] {
        guard let lines = viewportLines else {
            lineElements = [:]
            return []
        }
        let styles = stack.lineStyles
        let projection = stack.projection
        let text = buffer.textStorage.string as NSString
        var shown: [Int: NSAccessibilityElement] = [:]
        let elements = lines.compactMap { line -> NSAccessibilityElement? in
            guard let style = styles.style(ofLine: line), projection.role(ofLine: line) == .visible,
                  let range = buffer.lineIndex.range(ofLine: line), let row = rowFrame(ofLine: line, in: container) else { return nil }
            let content = text.substring(with: NSRange(location: range.lowerBound, length: range.count))
                .trimmingCharacters(in: .newlines)
            let label = "Line \(displayNumber(line)), \(content)"
            let value = palette.spokenName(style)
            // An edit the diff hasn't caught up with yet can change a kept line.
            let element = lineElements[line].flatMap { kept in
                kept.accessibilityLabel() == label && kept.accessibilityValue() as? String == value ? kept : nil
            } ?? makeLineElement(label: label, value: value)
            element.setAccessibilityFrameInParentSpace(row)
            shown[line] = element
            return element
        }
        lineElements = shown
        return elements
    }

    private func makeLineElement(label: String, value: String) -> NSAccessibilityElement {
        let element = NSAccessibilityElement()
        element.setAccessibilityRole(.staticText)
        element.setAccessibilityLabel(label)
        element.setAccessibilityValue(value)
        element.setAccessibilityParent(container)
        return element
    }

    /// The frames of this side's gaps in view, in `view`'s coordinates.
    func gapFrames(in view: NSView) -> [String: NSRect] {
        guard let layoutManager = textView.textLayoutManager else { return [:] }
        let frames = LeoGapOverlayPlacement(
            projection: stack.projection, lineIndex: buffer.lineIndex, layoutManager: layoutManager,
            containerOrigin: textView.textContainerOrigin, width: textView.bounds.width
        ).frames()
        return frames.mapValues { textView.convert($0, to: view) }
    }

    /// Stops showing the buffer: a shared document's other views keep it.
    func close() {
        scrollerStyleObservation = nil
        stack.onRevealHidden = nil
        stack.onOverlaysLaidOut = nil
        stack.close()
        container.removeFromSuperview()
    }
}

private extension NSScroller {
    /// Lays the track and knob out again for the scroller's frame, which
    /// AppKit does only when a knob value changes.
    func layOutKnobAgain() {
        let proportion = knobProportion
        knobProportion = proportion == 0 ? 1 : 0
        knobProportion = proportion
    }
}

/// The changed characters of one line, and the line's text they were found
/// in: a line whose text moved or changed since gets none.
struct LeoDiffLineTokens: Equatable {
    let text: String
    let ranges: [Range<Int>]
}

/// A diff side's own paragraph decoration: every row pinned to one height and
/// never wrapped (alignment depends on it), and intra-line changes filled.
@MainActor
final class LeoDiffSideDecorator: LeoParagraphDecorator {
    let lineHeight: CGFloat
    let tokenFill: NSColor
    var lineIndex: () -> LeoLineIndex = { LeoLineIndex("") }
    private(set) var tokens: [Int: LeoDiffLineTokens] = [:]
    /// A line's own fill, where its side doesn't decide it (an inline diff's removed and added lines share a view).
    var fillForLine: ((Int) -> NSColor)?

    init(lineHeight: CGFloat, tokenFill: NSColor) {
        self.lineHeight = lineHeight
        self.tokenFill = tokenFill
    }

    /// Takes the new tokens; returns the lines whose fill changed.
    func setTokens(_ new: [Int: LeoDiffLineTokens]) -> [Int] {
        let changed = Set(new.keys).union(tokens.keys).filter { new[$0] != tokens[$0] }
        tokens = new
        return changed.sorted()
    }

    func decorates(_ range: NSRange) -> Bool { true }

    func decorate(_ paragraph: NSMutableAttributedString, at range: NSRange) {
        guard paragraph.length > 0 else { return }
        let whole = NSRange(location: 0, length: paragraph.length)
        let existing = paragraph.attribute(.paragraphStyle, at: 0, effectiveRange: nil) as? NSParagraphStyle ?? .default
        guard let style = existing.mutableCopy() as? NSMutableParagraphStyle else { return }
        style.minimumLineHeight = lineHeight
        style.maximumLineHeight = lineHeight
        style.lineBreakMode = .byClipping
        paragraph.addAttribute(.paragraphStyle, value: style, range: whole)
        let line = lineIndex().line(at: range.location)
        guard !tokens.isEmpty, let entry = tokens[line] else { return }
        let fill = fillForLine?(line) ?? tokenFill
        var text = paragraph.string
        // "\r\n" is one Character, so this drops a CRLF ending whole.
        while let last = text.last, last.isNewline { text.removeLast() }
        guard text == entry.text else { return }
        for token in entry.ranges where token.upperBound <= paragraph.length {
            paragraph.addAttribute(.backgroundColor, value: fill, range: NSRange(location: token.lowerBound, length: token.count))
        }
    }
}

enum LeoDiffColors {
    static func tokenFill(_ side: LeoSideBySideLayout.Side) -> NSColor {
        side == .old ? .systemRed.withAlphaComponent(0.3) : .systemGreen.withAlphaComponent(0.3)
    }

    static func band(_ style: LeoLineStyle) -> NSColor {
        LeoDiffPalette.diff.fill(style)
    }
}

/// A diff side's line bands: their colours, what VoiceOver calls them, and
/// whether − and + mark them in the gutter.
struct LeoDiffPalette {
    var removed: NSColor
    var added: NSColor
    var removedName: String
    var addedName: String
    var showsMarkers: Bool

    /// Removed lines red, added green.
    static let diff = LeoDiffPalette(
        removed: .systemRed.withAlphaComponent(0.14), added: .systemGreen.withAlphaComponent(0.14),
        removedName: "Removed", addedName: "Added", showsMarkers: true)

    func fill(_ style: LeoLineStyle) -> NSColor { style == .removed ? removed : added }

    func spokenName(_ style: LeoLineStyle) -> String { style == .removed ? removedName : addedName }
}

/// − and + beside removed and added lines.
@MainActor
final class LeoDiffMarkerLane: LeoGutterLane {
    static let laneWidth: CGFloat = 16

    let side: LeoSideBySideLayout.Side
    var styles: () -> LeoLineStyles = { .none }
    private let font = NSFont.monospacedSystemFont(ofSize: NSFont.smallSystemFontSize, weight: .medium)

    init(side: LeoSideBySideLayout.Side) {
        self.side = side
    }

    var width: CGFloat { Self.laneWidth }

    func draw(_ rows: [LeoGutterRow], originX: CGFloat) {
        let styles = styles()
        guard !styles.isEmpty else { return }
        for row in rows {
            guard let style = styles.style(ofLine: row.line) else { continue }
            let marker = (style == .removed ? "−" : "+") as NSString
            let attributes: [NSAttributedString.Key: Any] = [
                .font: font, .foregroundColor: style == .removed ? NSColor.systemRed : NSColor.systemGreen,
            ]
            let size = marker.size(withAttributes: attributes)
            marker.draw(
                at: NSPoint(x: originX + (Self.laneWidth - size.width) / 2, y: row.minY + (row.firstLineHeight - size.height) / 2),
                withAttributes: attributes)
        }
    }
}

/// The removed or added band continued across the gutter (it draws the whole
/// gutter's width, from the first lane).
@MainActor
final class LeoDiffBandLane: LeoGutterLane {
    var styles: () -> LeoLineStyles = { .none }
    var gutterWidth: () -> CGFloat = { 0 }
    private let palette: LeoDiffPalette

    init(palette: LeoDiffPalette = .diff) {
        self.palette = palette
    }

    var width: CGFloat { 0 }

    func draw(_ rows: [LeoGutterRow], originX: CGFloat) {
        let styles = styles()
        guard !styles.isEmpty else { return }
        let width = gutterWidth()
        for row in rows {
            guard let style = styles.style(ofLine: row.line) else { continue }
            palette.fill(style).setFill()
            NSRect(x: 0, y: row.minY, width: width, height: row.height).fill()
        }
    }
}

/// A row one side has no line on: hatched, as an empty half of the pair.
final class LeoDiffPadView: NSView {
    static let stripeSpacing: CGFloat = 6

    override init(frame: NSRect) {
        super.init(frame: frame)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func draw(_ dirtyRect: NSRect) {
        NSColor.separatorColor.withAlphaComponent(0.5).setStroke()
        let path = NSBezierPath()
        path.lineWidth = 1
        var x = -bounds.height
        while x < bounds.width {
            path.move(to: NSPoint(x: x, y: bounds.height))
            path.line(to: NSPoint(x: x + bounds.height, y: 0))
            x += Self.stripeSpacing
        }
        NSGraphicsContext.saveGraphicsState()
        bounds.clip()
        path.stroke()
        NSGraphicsContext.restoreGraphicsState()
    }
}

/// One side's gutter and scroll view. To VoiceOver it also lists the
/// changed lines on screen, so a VoiceOver user hears which lines changed.
final class LeoDiffSideContainer: NSView {
    var changedLines: (() -> [NSAccessibilityElement])?
    /// A click on the line numbers, at this point in the container (the gutter does not take clicks itself).
    var onGutterClick: ((NSPoint) -> Void)?
    var gutterWidth: () -> CGFloat = { 0 }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let onGutterClick, point.x < gutterWidth() else { return super.mouseDown(with: event) }
        onGutterClick(point)
    }

    override func accessibilityChildren() -> [Any]? {
        (super.accessibilityChildren() ?? []) + (changedLines?() ?? [])
    }
}

extension LeoDiffSide {
    /// The width a vertical scroller takes at this side's right edge (0 without one): comment boxes keep clear of it.
    var verticalScrollerReserve: CGFloat {
        guard scrollView.hasVerticalScroller else { return 0 }
        return NSScroller.scrollerWidth(for: .regular, scrollerStyle: scrollView.scrollerStyle)
    }

    /// The container's frame in `layer`, without the scroller's strip: where a box may go.
    func commentContainer(in layer: NSView) -> NSRect {
        var frame = container.convert(container.bounds, to: layer)
        frame.size.width = max(0, frame.width - verticalScrollerReserve)
        return frame
    }
}
