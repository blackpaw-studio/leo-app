import AppKit
import LeoKit

/// Moves carets the way the text view moves its own (engine M2, step 8):
/// up and down, and the line a new caret goes on (⌃⇧↑/↓), follow TextKit's
/// layout, so a line is a line on screen. A fold's hidden lines aren't laid
/// out, so they are skipped, and a wrapped line is several. The goal is an
/// x in the text container, kept across a run of vertical moves (spike
/// gotcha 6). Moves along a line (character, word, line ends) are the
/// logical navigator's.
@MainActor
struct LeoTextKitCaretNavigator: @preconcurrency LeoCaretNavigator {
    private let textView: LeoEditorTextView
    private let logical: LeoLogicalCaretNavigator

    init(textView: LeoEditorTextView) {
        self.textView = textView
        logical = LeoLogicalCaretNavigator(text: textView.buffer.textStorage.mutableString, lines: textView.buffer.lineIndex)
    }

    func destination(of caret: LeoCaret, _ movement: LeoCaretMovement, extending: Bool) -> LeoCaret {
        guard movement == .up || movement == .down,
              let moved = verticalMove(from: caret, up: movement == .up) else {
            return logical.destination(of: caret, movement, extending: extending)
        }
        // Up on the first line goes to its start, down on the last to its end, as AppKit does.
        let head = moved.isSameLine ? (movement == .up ? 0 : textView.textLength) : moved.offset
        return LeoCaret(anchor: extending ? caret.anchor : head, head: head, goalX: moved.goal)
    }

    func caretOnAdjacentLine(of caret: LeoCaret, _ direction: LeoCaretDirection) -> LeoCaret? {
        guard let moved = verticalMove(from: caret, up: direction == .above), !moved.isSameLine else { return nil }
        return LeoCaret(anchor: moved.offset, head: moved.offset, goalX: moved.goal)
    }

    /// Where TextKit puts `caret`'s head one line up or down, aiming at its
    /// goal (its own x on the first move of a run); nil without layout.
    private func verticalMove(from caret: LeoCaret, up: Bool) -> (offset: Int, goal: Double, isSameLine: Bool)? {
        guard let layoutManager = textView.textLayoutManager, let content = layoutManager.textContentManager,
              let location = content.location(layoutManager.documentRange.location, offsetBy: caret.head),
              let start = caretRect(at: location, in: layoutManager) else { return nil }
        let goal = caret.goalX ?? Double(start.minX)
        let selection = NSTextSelection(location, affinity: .downstream)
        selection.anchorPositionOffset = CGFloat(goal)
        guard let moved = layoutManager.textSelectionNavigation.destinationSelection(
                for: selection, direction: up ? .up : .down, destination: .character, extending: false, confined: false),
              let target = moved.textRanges.first?.location,
              let end = caretRect(at: target, in: layoutManager) else { return nil }
        let offset = content.offset(from: layoutManager.documentRange.location, to: target)
        return (offset, goal, abs(end.midY - start.midY) < start.height / 2)
    }

    /// The caret's rect at `location`, in text container coordinates.
    private func caretRect(at location: NSTextLocation, in layoutManager: NSTextLayoutManager) -> CGRect? {
        layoutManager.ensureLayout(for: NSTextRange(location: location))
        var found: CGRect?
        layoutManager.enumerateTextSegments(in: NSTextRange(location: location), type: .standard, options: [.rangeNotRequired]) { _, rect, _, _ in
            found = rect
            return false
        }
        return found
    }
}
