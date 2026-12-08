import AppKit
import Carbon.HIToolbox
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

    // MARK: - Keys

    /// ⌘D is Select Next Occurrence while this view has the keyboard, ahead
    /// of the menu's Split Right (orchestrator decision 1). Anywhere else, or
    /// without multi-cursor (a diff side), it is left to the menu.
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        if let multiCursor, window?.firstResponder === self, Self.isSelectNextOccurrenceKey(event) {
            multiCursor.selectNextOccurrence()
            return true
        }
        return super.performKeyEquivalent(with: event)
    }

    /// ⌃⇧↑/↓ add a caret above or below: here only, never a menu key
    /// equivalent, so a terminal still gets them. An input method's
    /// composition keeps its keys.
    override func keyDown(with event: NSEvent) {
        if let multiCursor, !hasMarkedText(), let direction = Self.addCaretDirection(for: event) {
            multiCursor.addCaret(direction)
            return
        }
        super.keyDown(with: event)
    }

    /// Edit ▸ Find ▸ Select Next Occurrence.
    @objc func selectNextOccurrence(_ sender: Any?) {
        multiCursor?.selectNextOccurrence()
    }

    override func resignFirstResponder() -> Bool {
        let resigned = super.resignFirstResponder()
        if resigned { multiCursor?.caretOverlay.focusDidChange(hasFocus: false) }
        return resigned
    }

    private static let shortcutModifiers: NSEvent.ModifierFlags = [.command, .shift, .option, .control]

    static func isSelectNextOccurrenceKey(_ event: NSEvent) -> Bool {
        event.type == .keyDown && event.modifierFlags.intersection(shortcutModifiers) == [.command]
            && event.charactersIgnoringModifiers?.lowercased() == "d"
    }

    static func addCaretDirection(for event: NSEvent) -> LeoCaretDirection? {
        guard event.type == .keyDown, event.modifierFlags.intersection(shortcutModifiers) == [.control, .shift] else { return nil }
        switch Int(event.keyCode) {
        case kVK_UpArrow: return .above
        case kVK_DownArrow: return .below
        default: return nil
        }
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
