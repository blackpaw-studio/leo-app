import AppKit
import LeoKit

/// The text view's side of its projection: hidden text is revealed before
/// an edit reaches it, and accessibility reads the projection (a placeholder
/// row reads its label; overlay views are children).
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
        for (range, replacement) in zip(ranges, replacements) where range.location != NSNotFound {
            let edit = LeoLineEdit(range: range.location..<NSMaxRange(range), replacement: replacement)
            for hidden in stack.projection.hiddenRanges(touchedBy: edit, in: index) {
                stack.revealHidden(touching: hidden.lines.lowerBound...(hidden.lines.upperBound - 1), forEditing: true)
            }
        }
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
        guard let stack = viewStack, !stack.projection.hiddenRanges.isEmpty, !isMakingUserEdit else { return }
        let reveals = revealing && !isReplayingUndo
        guard stack.buffer?.textStorage.editedMask.isEmpty ?? true else {
            DispatchQueue.main.async { [weak self] in self?.selectionDidSettle(revealing: reveals) }
            return
        }
        if reveals { revealSelectionInsideHiddenText(in: stack) }
        snapSelectionOutOfHiddenText(in: stack)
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
    /// region.
    private func revealSelectionInsideHiddenText(in stack: LeoEditorViewStack) {
        let ranges = selectedRanges.map(\.rangeValue)
        guard ranges.count == 1, let selection = ranges.first, selection.location != NSNotFound else { return }
        let index = lineIndex
        let first = index.line(at: selection.location)
        let last = index.line(at: selection.length > 0 ? NSMaxRange(selection) - 1 : selection.location)
        let hidden = stack.projection.hiddenRanges(intersecting: first...first)
        guard let range = hidden.first, range.lines.contains(last) else { return }
        stack.revealHidden(touching: first...last, forEditing: false)
    }

    /// Any selection end still inside hidden text (the owner kept it hidden,
    /// or the selection reaches outside, like Shift-Down onto a placeholder
    /// row) moves to that text's edge, so an edit through the selection
    /// never takes part of it.
    private func snapSelectionOutOfHiddenText(in stack: LeoEditorViewStack) {
        guard !stack.projection.hiddenRanges.isEmpty else { return }
        let ranges = selectedRanges.map(\.rangeValue)
        let snapped = ranges.map(stack.snappedOutOfHiddenText)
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

    /// AppKit already counts display rows (hidden lines aren't enumerated);
    /// a placeholder row's line is the whole hidden range, not its first line.
    override func accessibilityRange(forLine line: Int) -> NSRange {
        let range = super.accessibilityRange(forLine: line)
        guard let hidden = placeholder(at: range.location) else { return range }
        return lineIndex.characterRange(ofLines: hidden.lines)
    }

    /// A placeholder row reads its label ("Show 12 unchanged lines").
    override func accessibilityString(for range: NSRange) -> String? {
        if let hidden = placeholder(at: range.location), lineIndex.characterRange(ofLines: hidden.lines) == range {
            return hidden.placeholder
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
