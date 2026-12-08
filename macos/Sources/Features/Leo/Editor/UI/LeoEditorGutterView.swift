import AppKit
import LeoKit

/// The editor's gutter: a sibling of the scroll view that follows its clip
/// view's bounds (not an `NSRulerView`, which forces TextKit 1). Rows come
/// from a `LeoGutterRowSource`, drawn by its lanes, left to right.
@MainActor
final class LeoEditorGutterView: NSView {
    let lineNumbers: LeoLineNumberLane
    let changeBars = LeoChangeBarLane()
    let foldLane: LeoFoldLane
    private(set) var lanes: [LeoGutterLane]
    private weak var scrollView: NSScrollView?
    private weak var textView: LeoEditorTextView?
    private let rowSource: LeoGutterRowSource
    private var observers: [NSObjectProtocol] = []
    private var widthConstraint: NSLayoutConstraint?

    /// `lanes` picks the lanes, left to right, from the line numbers and the
    /// change bars (by default bars, numbers, then `foldLane`: the fold chevrons).
    init(
        scrollView: NSScrollView, textView: LeoEditorTextView, rowSource: LeoGutterRowSource? = nil,
        lanes: ((LeoLineNumberLane, LeoChangeBarLane) -> [LeoGutterLane])? = nil
    ) {
        self.scrollView = scrollView
        self.textView = textView
        self.rowSource = rowSource ?? LeoTextKit2GutterRowSource(textView: textView)
        lineNumbers = LeoLineNumberLane(font: textView.theme.font)
        foldLane = LeoFoldLane(controller: { [weak textView] in textView?.viewStack?.foldController })
        self.lanes = lanes?(lineNumbers, changeBars) ?? [changeBars, lineNumbers, foldLane]
        super.init(frame: .zero)
        clipsToBounds = true
        widthConstraint = widthAnchor.constraint(equalToConstant: 0)
        widthConstraint?.isActive = true
        scrollView.contentView.postsBoundsChangedNotifications = true
        observers.append(NotificationCenter.default.addObserver(
            forName: NSView.boundsDidChangeNotification, object: scrollView.contentView, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.needsDisplay = true } })
        observers.append(NotificationCenter.default.addObserver(
            forName: NSView.frameDidChangeNotification, object: textView, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.needsDisplay = true } })
        observers.append(NotificationCenter.default.addObserver(
            forName: LeoFoldController.didChange, object: textView, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.needsDisplay = true } })
        textView.onLineIndexChange = { [weak self] in self?.contentChanged() }
        contentChanged()
    }

    required init?(coder: NSCoder) { nil }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
    }

    override var isFlipped: Bool { true }

    /// The text changed (or a new one loaded): the width may change with
    /// the line count.
    func contentChanged() {
        guard let textView else { return }
        lineNumbers.lineCount = textView.lineIndex.lineCount
        updateWidth()
        needsDisplay = true
    }

    /// Replaces the bars (an empty list draws none).
    func setChanges(_ changes: [LeoLineChange]) {
        changeBars.changes = changes
        needsDisplay = true
    }

    /// The gutter's width: its lanes side by side.
    var fittingWidth: CGFloat { lanes.reduce(0) { $0 + $1.width } }

    private func updateWidth() {
        let target = fittingWidth
        guard widthConstraint?.constant != target else { return }
        widthConstraint?.constant = target
        invalidateIntrinsicContentSize()
    }

    /// The rows in view, in gutter coordinates: the text view's, moved by
    /// where its origin lands in the gutter (the two share a top edge, so
    /// this is how far the clip view has scrolled).
    var visibleRows: [LeoGutterRow] {
        guard let textView else { return [] }
        let offset = convert(NSPoint.zero, from: textView).y
        return rowSource.rows(in: textView.visibleRect).map { $0.shifted(by: offset) }
    }

    // MARK: - Folds

    /// The fold chevrons in view, in the gutter's coordinates; none when
    /// the gutter has no fold lane.
    var foldChevrons: [LeoFoldChevron] {
        guard let index = lanes.firstIndex(where: { $0 === foldLane }) else { return [] }
        let originX = lanes[..<index].reduce(0) { $0 + $1.width }
        return foldLane.chevrons(for: visibleRows, originX: originX)
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        guard let chevron = foldChevrons.first(where: { $0.rect.contains(point) }) else { return super.mouseDown(with: event) }
        foldLane.toggle(chevron)
    }

    /// The gutter is decorative to VoiceOver except for its chevrons, which are buttons.
    override func isAccessibilityElement() -> Bool { !foldChevrons.isEmpty }

    override func accessibilityRole() -> NSAccessibility.Role? { .group }

    override func accessibilityLabel() -> String? { "Code folding" }

    override func accessibilityChildren() -> [Any]? {
        foldChevrons.map { LeoFoldChevronElement(chevron: $0, lane: foldLane, parent: self) }
    }

    override func draw(_ dirtyRect: NSRect) {
        // AppKit may pass a dirty rect larger than the view (`clipsToBounds`
        // is off by default): fill only the gutter, never what is above it.
        NSColor.textBackgroundColor.setFill()
        dirtyRect.intersection(bounds).fill()
        let rows = visibleRows
        var originX: CGFloat = 0
        for lane in lanes {
            lane.draw(rows, originX: originX)
            originX += lane.width
        }
    }
}

/// The row source: the layout fragments TextKit 2 has for the visible text,
/// each mapped to its line through the text view's `LeoLineIndex`. It follows
/// the view's projection: hidden lines have no fragment, a placeholder row
/// gets no number, and a row starts at its text, below any gap above it.
@MainActor
final class LeoTextKit2GutterRowSource: LeoGutterRowSource {
    private weak var textView: LeoEditorTextView?
    /// Whether the empty line a final newline opens gets a row (an editor
    /// numbers it; a diff, where it is no line of either version, doesn't).
    private let numbersTrailingEmptyLine: Bool

    init(textView: LeoEditorTextView, numbersTrailingEmptyLine: Bool = true) {
        self.textView = textView
        self.numbersTrailingEmptyLine = numbersTrailingEmptyLine
    }

    func rows(in rect: NSRect) -> [LeoGutterRow] {
        guard let textView, let layoutManager = textView.textLayoutManager, let content = layoutManager.textContentManager else { return [] }
        let origin = textView.textContainerOrigin
        let index = textView.lineIndex
        let document = layoutManager.documentRange
        // Start at the fragment under the top edge; else where the viewport
        // starts (never the document's start: `ensuresLayout` would lay out
        // everything before the visible text in a big file).
        let topPoint = CGPoint(x: origin.x, y: max(rect.minY - origin.y, 0))
        let startLocation = layoutManager.textLayoutFragment(for: topPoint)?.rangeInElement.location
            ?? layoutManager.textViewportLayoutController.viewportRange?.location
            ?? document.location
        var rows: [LeoGutterRow] = []
        var lastLine = -1
        var reachedEnd = true
        layoutManager.enumerateTextLayoutFragments(from: startLocation, options: [.ensuresLayout]) { fragment in
            let frame = fragment.layoutFragmentFrame
            if frame.minY + origin.y >= rect.maxY {
                reachedEnd = false
                return false
            }
            let offset = content.offset(from: document.location, to: fragment.rangeInElement.location)
            let line = index.line(at: offset)
            // A lone CR splits paragraphs but isn't a line break here.
            if line != lastLine, !(fragment is LeoPlaceholderFragment) {
                // A gap above the line is paragraph spacing inside its fragment.
                let text = fragment.textLineFragments.first?.typographicBounds
                let textTop = text?.minY ?? 0
                rows.append(LeoGutterRow(
                    line: line, minY: frame.minY + textTop + origin.y, height: fragment.linesBottom - textTop,
                    firstLineHeight: text?.height ?? frame.height
                ))
            }
            lastLine = line
            return true
        }
        let isLastLineShown = textView.viewStack.map { $0.projection.role(ofLine: index.lineCount - 1) == .visible } ?? true
        if numbersTrailingEmptyLine, reachedEnd, isLastLineShown,
           let extra = trailingEmptyLineRow(after: lastLine, in: layoutManager, index: index, origin: origin), extra.minY < rect.maxY {
            rows.append(extra)
        }
        return rows
    }

    /// TextKit 2 lays out no fragment for the empty line a trailing newline
    /// opens; its row sits where the caret would, at the end of the text.
    private func trailingEmptyLineRow(
        after lastLine: Int, in layoutManager: NSTextLayoutManager, index: LeoLineIndex, origin: NSPoint
    ) -> LeoGutterRow? {
        let line = index.lineCount - 1
        guard line > lastLine, line > 0 else { return nil }
        let end = layoutManager.documentRange.endLocation
        guard let caretRange = NSTextRange(location: end, end: end) else { return nil }
        var row: LeoGutterRow?
        layoutManager.enumerateTextSegments(in: caretRange, type: .standard, options: [.rangeNotRequired]) { _, frame, _, _ in
            row = LeoGutterRow(line: line, minY: frame.minY + origin.y, height: frame.height, firstLineHeight: frame.height)
            return false
        }
        return row
    }
}
