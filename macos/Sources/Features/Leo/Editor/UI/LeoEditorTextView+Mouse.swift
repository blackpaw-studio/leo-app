import AppKit

/// The editor's clicks: one ordered chain of hooks, each taking the click
/// or passing it on, then AppKit's own handling. A fold's pill opens the
/// fold; multi-cursor adds its Option-click hooks here.
extension LeoEditorTextView {
    override func mouseDown(with event: NSEvent) {
        let hooks: [(NSEvent) -> Bool] = [unfoldIfPillClicked, trackMultiCursorGesture]
        if hooks.contains(where: { $0(event) }) { return }
        super.mouseDown(with: event)
    }

    /// A plain click on a fold's pill opens the fold, and the caret stays
    /// put (a modified click is someone else's: ⌥ adds a caret).
    private func unfoldIfPillClicked(_ event: NSEvent) -> Bool {
        guard event.modifierFlags.isDisjoint(with: [.shift, .control, .option, .command]), let stack = viewStack,
              let hidden = stack.foldPill(at: convert(event.locationInWindow, from: nil)) else { return false }
        if window?.firstResponder !== self { window?.makeFirstResponder(self) }
        stack.revealHidden(touching: hidden.closedLines, reason: .pointer)
        assertTextKit2()
        return true
    }

    /// ⌥-click adds or removes a caret, ⌥-drag selects a column (only with
    /// multi-cursor on; elsewhere AppKit's own ⌥-drag runs).
    private func trackMultiCursorGesture(_ event: NSEvent) -> Bool {
        guard let multiCursor, event.modifierFlags.intersection([.shift, .control, .option, .command]) == [.option] else { return false }
        if window?.firstResponder !== self { window?.makeFirstResponder(self) }
        multiCursor.trackOptionGesture(from: event)
        return true
    }
}
