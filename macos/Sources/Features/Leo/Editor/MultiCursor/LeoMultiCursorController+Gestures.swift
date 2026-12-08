import AppKit
import LeoKit

/// ⌥-click and ⌥-drag (engine M2, step 8; spike's tracking loop), and the
/// caret commands the keys and the fixture share.
extension LeoMultiCursorController {
    /// How far an ⌥-press must move before it is a column selection, in points.
    static let columnDragThreshold: CGFloat = 3

    /// ⌃⇧↑/↓: a caret on the line above the first caret, or below the last
    /// (lines as laid out, so a fold's hidden lines are skipped). It becomes
    /// primary. Nothing happens at the first or last line.
    func addCaret(_ direction: LeoCaretDirection) {
        guard let textView else { return }
        let current = selection
        let next = current.addingCaret(direction, using: makeNavigator(textView))
        guard next != current else { return }
        setSelection(next)
        scrollToPrimary()
    }

    /// A caret at `location` (the fixture's `cursor:`), unless one is there.
    func addCaret(at location: Int) {
        let current = selection
        guard !current.carets.contains(where: { $0.lower <= location && location <= $0.upper }) else { return }
        setSelection(current.togglingCaret(at: location))
    }

    /// One caret per visible line from `start` to `end`, spanning their
    /// visual columns (clamped to each line's end). Lines a fold hides get
    /// none: a caret there could not be seen or reached.
    func selectColumn(from start: LeoColumnPoint, to end: LeoColumnPoint) {
        guard let textView else { return }
        let text = textView.buffer.textStorage.mutableString
        let column = LeoMultiSelection.column(from: start, to: end, in: text, lines: textView.lineIndex, tabWidth: Self.tabWidth)
        let projection = textView.viewStack?.projection ?? .identity
        let index = textView.lineIndex
        let visible = column.carets.filter { projection.role(ofLine: index.line(at: $0.head)) == .visible }
        guard !visible.isEmpty else { return }
        setSelection(LeoMultiSelection(visible, primary: visible.contains(column.primary) ? column.primary : visible[visible.count - 1]))
    }

    /// An ⌥-press in the text: tracks the mouse until it is released. A move
    /// of `columnDragThreshold` or more selects a column, live; less is a
    /// click, which adds a caret there or removes the one already there.
    func trackOptionGesture(from event: NSEvent) {
        guard let textView, let window = textView.window else { return }
        let start = textView.convert(event.locationInWindow, from: nil)
        let before = selection
        var isColumn = false
        while let next = window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp]) {
            let point = textView.convert(next.locationInWindow, from: nil)
            if !isColumn, hypot(point.x - start.x, point.y - start.y) >= Self.columnDragThreshold { isColumn = true }
            if isColumn, let from = columnPoint(at: start), let to = columnPoint(at: point) {
                selectColumn(from: from, to: to)
                if next.type == .leftMouseDragged { textView.autoscroll(with: next) }
            }
            if next.type == .leftMouseUp { break }
        }
        guard !isColumn, let location = textView.insertionOffset(at: start) else { return }
        setSelection(before.togglingCaret(at: location))
    }

    /// The line and visual column under `point` (view coordinates). Past a
    /// line's end the column goes on in space widths, so a column dragged
    /// over a short line keeps the columns of the long ones.
    private func columnPoint(at point: NSPoint) -> LeoColumnPoint? {
        guard let textView, let offset = textView.insertionOffset(at: point) else { return nil }
        let text = textView.buffer.textStorage.mutableString
        let index = textView.lineIndex
        let line = index.line(at: offset)
        guard let lineRange = index.range(ofLine: line) else { return nil }
        var column = LeoVisualColumns.column(of: offset, lineStart: lineRange.lowerBound, in: text, tabWidth: Self.tabWidth)
        let spaceWidth = (" " as NSString).size(withAttributes: [.font: textView.buffer.theme.font]).width
        if offset == Self.contentEnd(of: lineRange, in: text), let endX = textView.caretX(at: offset), spaceWidth > 0 {
            column += max(0, Int(((point.x - endX) / spaceWidth).rounded()))
        }
        return LeoColumnPoint(line: line, column: column)
    }

    /// Where `line`'s text ends, before its line break.
    private static func contentEnd(of line: Range<Int>, in text: NSString) -> Int {
        var end = line.upperBound
        while end > line.lowerBound, let scalar = Unicode.Scalar(text.character(at: end - 1)),
              CharacterSet.newlines.contains(scalar) {
            end -= 1
        }
        return end
    }
}

extension LeoEditorTextView {
    /// The insertion point TextKit picks for `point` (view coordinates), as
    /// a click there would put it.
    func insertionOffset(at point: NSPoint) -> Int? {
        guard let layoutManager = textLayoutManager, let content = layoutManager.textContentManager else { return nil }
        let origin = textContainerOrigin
        let selections = layoutManager.textSelectionNavigation.textSelections(
            interactingAt: CGPoint(x: point.x - origin.x, y: point.y - origin.y),
            inContainerAt: layoutManager.documentRange.location, anchors: [], modifiers: [], selecting: false, bounds: .zero
        )
        guard let location = selections.first?.textRanges.first?.location else { return nil }
        return content.offset(from: layoutManager.documentRange.location, to: location)
    }

    /// The x of a caret at `offset`, in view coordinates; nil when it isn't laid out.
    func caretX(at offset: Int) -> CGFloat? {
        guard let layoutManager = textLayoutManager, let content = layoutManager.textContentManager,
              let location = content.location(layoutManager.documentRange.location, offsetBy: offset) else { return nil }
        var found: CGFloat?
        layoutManager.enumerateTextSegments(in: NSTextRange(location: location), type: .standard, options: [.rangeNotRequired]) { _, rect, _, _ in
            found = rect.minX
            return false
        }
        return found.map { $0 + textContainerOrigin.x }
    }
}
