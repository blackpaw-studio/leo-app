import AppKit
import LeoKit

/// The text view's side of its projection: hidden text is revealed before
/// an edit reaches it, and accessibility reads the projection (a placeholder
/// row reads its label, a fold's header row its folded lines; overlay views
/// are children).
extension LeoEditorTextView {
    /// Edits about to replace `ranges` with `replacements` (nil: attributes
    /// only, no text changes): any hidden range they would change in this
    /// view is expanded first. An edit changes a hidden range when it
    /// replaces some of its text or joins it to a visible line (deleting the
    /// line break above the first line after it counts); removing or adding
    /// whole lines beside it doesn't.
    func revealHiddenText(touching ranges: [NSRange], replacements: [String]?) {
        guard let stack = viewStack, !stack.projection.hiddenRanges.isEmpty, let replacements else { return }
        let index = lineIndex
        // Every edit's hidden ranges, asked of the projection as it is now (the edits are disjoint and a reveal
        // removes only the ranges it names), then revealed together: one show for a keystroke at many carets.
        let touched = zip(ranges, replacements).filter { $0.0.location != NSNotFound }.flatMap { range, replacement in
            let edit = LeoLineEdit(range: range.location..<NSMaxRange(range), replacement: replacement)
            return stack.projection.hiddenRanges(touchedBy: edit, in: index).map(\.closedLines)
        }
        stack.revealHidden(touchingAny: touched, reason: .edit)
    }

    /// A jump (go to line, a symbol, a link) is about to put the caret at
    /// `location`: hidden text holding it is revealed first.
    func revealHiddenText(holding location: Int) {
        guard let stack = viewStack, !stack.projection.hiddenRanges.isEmpty else { return }
        let line = lineIndex.line(at: location)
        stack.revealHidden(touching: line...line, reason: .selection(isUserMove: false))
    }

    /// The selection settled. While the text is mid-edit (another view's
    /// edit moving this caret), it waits for the edit to finish; a selection
    /// this view's own edit puts there (deleting the line above a
    /// placeholder row) isn't the user's and is left alone. Nor is the
    /// caret TextKit puts after the text an undo or redo restores (it lands
    /// on the placeholder row of the fold beside it): that never reveals,
    /// though the selection still moves out of hidden text. A settle that
    /// waits for an edit keeps that: whether it came from a replay is
    /// recorded when it is scheduled, as the replay is over when it runs
    /// (`revealing` carries it).
    func selectionDidSettle(revealing: Bool = true) {
        guard let stack = viewStack else { return }
        guard !stack.projection.hiddenRanges.isEmpty, !isMakingUserEdit else {
            stack.settledSelection = selectedRange()
            return
        }
        let reveals = revealing && !isReplayingUndo
        guard stack.buffer?.textStorage.editedMask.isEmpty ?? true else {
            DispatchQueue.main.async { [weak self] in self?.selectionDidSettle(revealing: reveals) }
            return
        }
        if reveals { revealSelectionInsideHiddenText(in: stack) }
        snapSelectionOutOfHiddenText(in: stack, from: stack.settledSelection)
        stack.settledSelection = selectedRange()
    }

    /// Whether the buffer is running an undo or a redo: the selection it
    /// moves is the edit's, not the user's.
    private var isReplayingUndo: Bool {
        let undoManager = buffer.undoManager
        return undoManager.isUndoing || undoManager.isRedoing
    }

    /// A selection inside one hidden range (a caret on its placeholder row,
    /// a find match in it) reveals it (Changes review decision 3). One that
    /// reaches outside doesn't: Select All must not expand every collapsed
    /// region. A caret is the user's move (a fold's owner keeps the fold and
    /// the caret steps past it); a selection with text in it is a jump.
    private func revealSelectionInsideHiddenText(in stack: LeoEditorViewStack) {
        let ranges = selectedRanges.map(\.rangeValue)
        guard ranges.count == 1, let selection = ranges.first, selection.location != NSNotFound else { return }
        let index = lineIndex
        let first = index.line(at: selection.location)
        let last = index.line(at: selection.length > 0 ? NSMaxRange(selection) - 1 : selection.location)
        let hidden = stack.projection.hiddenRanges(intersecting: first...first)
        guard let range = hidden.first, range.lines.contains(last) else { return }
        stack.revealHidden(touching: first...last, reason: .selection(isUserMove: selection.length == 0))
    }

    /// Any selection end still inside hidden text (the owner kept it hidden,
    /// or the selection reaches outside, like Shift-Down onto a placeholder
    /// row) moves to that text's edge, so an edit through the selection
    /// never takes part of it.
    private func snapSelectionOutOfHiddenText(in stack: LeoEditorViewStack, from previous: NSRange?) {
        guard !stack.projection.hiddenRanges.isEmpty else { return }
        let ranges = selectedRanges.map(\.rangeValue)
        let snapped = ranges.map { stack.snappedOutOfHiddenText($0, from: previous) }
        guard snapped != ranges else { return }
        isSnappingSelection = true
        defer { isSnappingSelection = false }
        setSelectedRanges(snapped.map { NSValue(range: $0) }, affinity: selectionAffinity, stillSelecting: false)
    }

    // MARK: - Accessibility

    /// The hidden range a placeholder row starting at `location` stands for.
    private func placeholder(at location: Int) -> LeoTextProjection.HiddenRange? {
        guard location != NSNotFound, let stack = viewStack, !stack.projection.hiddenRanges.isEmpty else { return nil }
        let index = lineIndex
        let line = index.line(at: location)
        guard index.range(ofLine: line)?.lowerBound == location, case .placeholder(let hidden) = stack.projection.role(ofLine: line) else {
            return nil
        }
        return hidden
    }

    /// The fold whose header row starts at `location`.
    private func fold(hostedAt location: Int) -> LeoTextProjection.HiddenRange? {
        guard location != NSNotFound, let stack = viewStack, !stack.projection.hiddenRanges.isEmpty else { return nil }
        let index = lineIndex
        let line = index.line(at: location)
        guard index.range(ofLine: line)?.lowerBound == location else { return nil }
        return stack.projection.inlineFold(endingAfterLine: line)
    }

    /// A fold's header row as one AX line: the header and the lines it holds.
    private func headerRowRange(of fold: LeoTextProjection.HiddenRange) -> NSRange {
        lineIndex.characterRange(ofLines: fold.rowLine..<fold.lines.upperBound)
    }

    /// AppKit already counts display rows (hidden lines aren't enumerated);
    /// a placeholder row's line is the whole hidden range, not its first
    /// line, and a fold's header row holds the folded lines too.
    override func accessibilityRange(forLine line: Int) -> NSRange {
        let range = super.accessibilityRange(forLine: line)
        if let hidden = placeholder(at: range.location) { return lineIndex.characterRange(ofLines: hidden.lines) }
        if let fold = fold(hostedAt: range.location) { return headerRowRange(of: fold) }
        return range
    }

    /// A placeholder row reads its label ("Show 12 unchanged lines"); a
    /// fold's header row its text and what it holds ("init() {, 1 line folded").
    override func accessibilityString(for range: NSRange) -> String? {
        if let hidden = placeholder(at: range.location), lineIndex.characterRange(ofLines: hidden.lines) == range {
            return hidden.placeholder
        }
        if let fold = fold(hostedAt: range.location), let stack = viewStack, headerRowRange(of: fold) == range {
            let end = stack.headerEnd(of: fold, in: lineIndex)
            let header = (string as NSString).substring(with: NSRange(location: range.location, length: end - range.location))
            return "\(header.trimmingCharacters(in: .whitespaces)), \(stack.inlinePresentation(of: fold).foldedLabel)"
        }
        return super.accessibilityString(for: range)
    }

    /// NSTextView doesn't list its subviews as children: the overlays in
    /// view (comment boxes, hunk headers) are added, and so are the
    /// placeholder rows in view, as buttons whose press reveals them.
    override func accessibilityChildren() -> [Any]? {
        let overlays: [Any] = viewStack?.shownOverlays.map(\.contentView) ?? []
        let pills: [Any] = viewStack?.accessibilityPills() ?? []
        guard !overlays.isEmpty || !pills.isEmpty else { return super.accessibilityChildren() }
        return (super.accessibilityChildren() ?? []) + overlays + pills
    }

    /// A point over an overlay hits it, not the text behind (spike Gotcha 6);
    /// one over a placeholder row hits its button.
    override func accessibilityHitTest(_ point: NSPoint) -> Any? {
        guard let window, let stack = viewStack else { return super.accessibilityHitTest(point) }
        for overlay in stack.shownOverlays where window.convertToScreen(overlay.convert(overlay.bounds, to: nil)).contains(point) {
            return overlay.contentView.accessibilityHitTest(point) ?? overlay.contentView
        }
        if let pill = stack.accessibilityPills().first(where: { $0.accessibilityFrame().contains(point) }) { return pill }
        return super.accessibilityHitTest(point)
    }
}
