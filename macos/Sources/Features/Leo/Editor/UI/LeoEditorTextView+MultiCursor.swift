import AppKit
import LeoKit

/// The text view's side of multi-cursor editing (engine M2): the commands
/// and typing AppKit sends go to the controller first, which runs them at
/// every caret or collapses to the primary and lets AppKit run them once
/// (plan decision 8). Accessibility reports the primary caret. With
/// multi-cursor off (`multiCursor` nil), everything is AppKit's.
extension LeoEditorTextView {
    /// The carets the status bar counts (1 without multi-cursor).
    var cursorCount: Int { multiCursor?.cursorCount ?? 1 }

    /// An input method's composition goes in at one caret: collapse first,
    /// so nothing typed is lost.
    override func setMarkedText(_ string: Any, selectedRange: NSRange, replacementRange: NSRange) {
        multiCursor?.collapse()
        super.setMarkedText(string, selectedRange: selectedRange, replacementRange: replacementRange)
    }

    /// Every key-bound command comes through here.
    override func doCommand(by selector: Selector) {
        if multiCursor?.perform(selector) == true { return }
        super.doCommand(by: selector)
    }

    /// Menu items and direct calls bypass `doCommand(by:)`.
    override func deleteBackward(_ sender: Any?) {
        if multiCursor?.perform(#selector(deleteBackward(_:))) == true { return }
        super.deleteBackward(sender)
    }

    override func deleteForward(_ sender: Any?) {
        if multiCursor?.perform(#selector(deleteForward(_:))) == true { return }
        super.deleteForward(sender)
    }

    override func cancelOperation(_ sender: Any?) {
        if multiCursor?.perform(#selector(cancelOperation(_:))) == true { return }
        super.cancelOperation(sender)
    }

    /// Paste, cut and Delete run once, at the primary (decision 8).
    override func paste(_ sender: Any?) {
        multiCursor?.collapse()
        super.paste(sender)
    }

    override func pasteAsPlainText(_ sender: Any?) {
        multiCursor?.collapse()
        super.pasteAsPlainText(sender)
    }

    override func cut(_ sender: Any?) {
        multiCursor?.collapse()
        super.cut(sender)
    }

    override func delete(_ sender: Any?) {
        multiCursor?.collapse()
        super.delete(sender)
    }

    // MARK: - Accessibility

    /// The primary caret, not AppKit's first range (spike gotcha 7).
    override func accessibilitySelectedTextRange() -> NSRange {
        guard let selection = multiCursor?.selection, selection.isMulti else { return super.accessibilitySelectedTextRange() }
        return selection.primary.range
    }

    override func accessibilityInsertionPointLineNumber() -> Int {
        guard let selection = multiCursor?.selection, selection.isMulti else { return super.accessibilityInsertionPointLineNumber() }
        return accessibilityLine(for: selection.primary.head)
    }
}
