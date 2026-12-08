import AppKit
import LeoKit

/// Several carets in one editor view (engine M2, multi-cursor spike). The
/// model (`LeoMultiSelection`) is the source of truth while there is more
/// than one caret: AppKit keeps and draws only one, so its selected ranges
/// mirror the model (every non-empty range, or the primary when all are
/// carets). A user move that leaves AppKit's selection anywhere else (a
/// click, Select All, a find) hands the selection back to AppKit.
///
/// A keystroke at several carets is one batch: the edits go through the text
/// view's `shouldChangeText(inRanges:)` (fold reveal, the owner's veto, and
/// NSTextView's undo registration), land last to first in one storage edit
/// inside every view's editing transaction, and make one undo step that puts
/// every caret back both ways. With one caret nothing is intercepted.
@MainActor
final class LeoMultiCursorController {
    /// What one keystroke does at every caret, by the command AppKit sends.
    static let editCommands: [Selector: LeoMultiEditCommand] = [
        #selector(NSResponder.deleteBackward(_:)): .deleteBackward,
        #selector(NSResponder.deleteForward(_:)): .deleteForward,
        #selector(NSResponder.insertNewline(_:)): .insert("\n"),
        #selector(NSResponder.insertTab(_:)): .insert("\t"),
    ]
    /// Esc: back to the primary caret.
    static let collapseCommands: Set<Selector> = [
        #selector(NSResponder.cancelOperation(_:)),
        #selector(NSResponder.complete(_:)),
    ]
    static let typingActionName = "Typing"
    /// Visual columns per tab for ⌥-drag (as the logical navigator counts them).
    static let tabWidth = 4

    private(set) weak var textView: LeoEditorTextView?
    /// The carets as last set, and the buffer they belong to (a caret in
    /// another document's text means nothing here).
    private var stored: LeoMultiSelection?
    private weak var storedBuffer: LeoEditorBuffer?
    /// While the controller itself writes AppKit's selection or the text:
    /// what AppKit does then is the controller's doing, not the user's.
    private(set) var isSyncing = false
    /// An undo or redo moved AppKit's selection here and no caret step of a
    /// batch has put the carets back yet (a single-caret edit's undo).
    private var replayMovedSelection = false
    private var announcedCount = 1
    private var undoObservers: [NSObjectProtocol] = []

    /// Speaks a count change ("3 cursors"); VoiceOver by default.
    var announce: (String) -> Void
    /// Called when the number of carets changes (the status bar shows it).
    var onCursorCountChange: (() -> Void)?
    /// The next drag or release of an ⌥-gesture: the window's event queue
    /// (nil ends the gesture).
    var nextGestureEvent: (NSWindow) -> NSEvent? = { window in
        window.nextEvent(matching: [.leftMouseDragged, .leftMouseUp])
    }
    /// Moves carets: by TextKit's layout, as the text view moves its own.
    var makeNavigator: (LeoEditorTextView) -> any LeoCaretNavigator = { textView in
        LeoTextKitCaretNavigator(textView: textView)
    }

    /// Draws the carets AppKit doesn't.
    let caretOverlay: LeoCaretOverlay

    init(textView: LeoEditorTextView) {
        self.textView = textView
        caretOverlay = LeoCaretOverlay(textView: textView)
        announce = { [weak textView] message in
            guard let textView else { return }
            NSAccessibility.post(element: textView, notification: .announcementRequested, userInfo: [
                .announcement: message, .priority: NSAccessibilityPriorityLevel.high.rawValue,
            ])
        }
        undoObservers = [NSNotification.Name.NSUndoManagerDidUndoChange, .NSUndoManagerDidRedoChange].map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: nil) { [weak self] notification in
                let undoManager = (notification.object as AnyObject?).map(ObjectIdentifier.init)
                MainActor.assumeIsolated { self?.replayDidEnd(undoManager) }
            }
        }
    }

    deinit {
        undoObservers.forEach(NotificationCenter.default.removeObserver)
    }

    // MARK: - Selection

    /// The carets: the model's while they still describe what AppKit shows
    /// (always, with several), otherwise AppKit's own selection.
    var selection: LeoMultiSelection {
        let appKit = appKitRanges
        guard let carets = liveCarets, carets.isMulti || Self.mirror(of: carets) == appKit else {
            return Self.selection(from: appKit)
        }
        return carets
    }

    var cursorCount: Int { selection.carets.count }

    /// Makes `selection` the carets (clamped to the text) and mirrors it into AppKit.
    func setSelection(_ selection: LeoMultiSelection) {
        guard let textView else { return }
        let clamped = Self.clamped(selection, to: textView.textLength)
        replayMovedSelection = false
        stored = clamped
        storedBuffer = textView.buffer
        let ranges = Self.mirror(of: clamped)
        if ranges != appKitRanges {
            syncing { textView.setSelectedRanges(ranges.map { NSValue(range: $0) }, affinity: .downstream, stillSelecting: false) }
        }
        selectionDidChange()
    }

    /// Only the primary caret is left (Esc, a reload, a composition starting).
    func collapse() {
        let current = selection
        guard current.isMulti else { return }
        setSelection(current.collapsed())
    }

    /// ⌘D: the word at an empty primary, else the next occurrence of its
    /// text. A match inside text this view hides is revealed (decision 3).
    func selectNextOccurrence() {
        guard let textView else { return }
        let current = selection
        let next = current.addingNextOccurrence(in: textView.buffer.textStorage.mutableString)
        guard next != current else { return }
        revealHiddenText(at: next.primary)
        setSelection(next)
        scrollToPrimary()
    }

    /// AppKit's selection changed (the text view's `setSelectedRanges`).
    /// Unless the controller set it, an undo replayed it, or another view's
    /// edit moved it, it is the user's: AppKit's selection is then the truth.
    func appKitSelectionDidChange() {
        defer { selectionDidChange() }
        guard !isSyncing, let carets = liveCarets, let textView else { return }
        let isStorageQuiet = textView.buffer.textStorage.editedMask.isEmpty
        if isReplayingUndo {
            // A batch's caret step puts its carets back once the text is in;
            // anything else the replay leaves is settled when it ends.
            if isStorageQuiet { replayMovedSelection = true }
            return
        }
        // Mid-edit and not this view's own edit: another view's edit moving
        // this caret (`textWillChange` already moved the carets).
        guard isStorageQuiet || textView.isMakingUserEdit else { return }
        guard appKitRanges != Self.mirror(of: carets) else { return }
        stored = nil
    }

    /// The text is about to change (any view's edit, an undo, a reload): the
    /// carets move with it. A batch of this controller's own sets them itself.
    func textWillChange(_ edit: LeoLineEdit) {
        guard !isSyncing, let carets = liveCarets else { return }
        stored = carets.shifted(by: edit)
    }

    // MARK: - Commands

    /// A command AppKit sends (a key binding, a menu item, a direct call).
    /// With several carets, the edit and move commands run at each and Esc
    /// collapses; anything else collapses to the primary and is left to the
    /// text view (false). With one caret, nothing is handled.
    func perform(_ command: Selector) -> Bool {
        guard selection.isMulti else { return false }
        if let edit = Self.editCommands[command] {
            apply(edit)
            return true
        }
        if let step = LeoMultiCursorMoves.commands[command] {
            move(by: step.movement, extending: step.extending)
            return true
        }
        collapse()
        return Self.collapseCommands.contains(command)
    }

    /// Typed text. True when it went in at every caret; false leaves it to
    /// the text view (one caret, or collapsed first: a composition or a
    /// replacement range, like a press-and-hold accent, edits one place).
    func insertText(_ string: Any, replacementRange: NSRange) -> Bool {
        guard let textView, selection.isMulti else { return false }
        guard !textView.hasMarkedText(), replacementRange.location == NSNotFound else {
            collapse()
            return false
        }
        let text = (string as? NSAttributedString)?.string ?? (string as? String) ?? ""
        apply(.insert(text))
        return true
    }

    private func move(by movement: LeoCaretMovement, extending: Bool) {
        guard let textView else { return }
        setSelection(selection.moving(movement, extending: extending, using: makeNavigator(textView)))
        scrollToPrimary()
    }

    // MARK: - Batches

    /// One keystroke at every caret: one storage edit, one undo step whose
    /// undo and redo both restore every caret (spike's undo pattern).
    private func apply(_ command: LeoMultiEditCommand) {
        guard let textView else { return }
        let buffer = textView.buffer
        let text = buffer.textStorage.mutableString
        let before = Self.clamped(selection, to: text.length)
        guard let batch = before.edit(command, in: text) else { return }
        let undoManager = buffer.undoManager
        let steps = LeoCaretUndoSteps(controller: self, buffer: buffer)
        buffer.breakUndoCoalescing()
        buffer.beginOwnUndoGroup()
        // Registered first, so it runs last on undo: after NSTextView's own
        // undo has put the text back (and reset the selection to one range).
        steps.register(apply: before, next: nil)
        let landed = syncing { edit(batch, in: textView) }
        if landed {
            // Runs last on redo, after the text is back.
            steps.register(apply: nil, next: batch.selectionAfter)
            undoManager.setActionName(Self.typingActionName)
        }
        undoManager.endUndoGrouping()
        // Beginning a group outside one opened the event's group around it:
        // closed too, so this keystroke is an undo step of its own.
        if undoManager.groupsByEvent, undoManager.groupingLevel == 1 { undoManager.endUndoGrouping() }
        guard landed else {
            // Refused: no step is left behind, and the carets stay put.
            undoManager.removeAllActions(withTarget: steps)
            return
        }
        buffer.breakUndoCoalescing()
        setSelection(batch.selectionAfter)
        scrollToPrimary()
    }

    /// Asks the text view (fold reveal, the owner's veto, undo registration),
    /// then makes the edits last to first inside every view's transaction.
    private func edit(_ batch: LeoMultiEditBatch, in textView: LeoEditorTextView) -> Bool {
        let ascending = batch.edits.reversed()
        let ranges = ascending.map { NSValue(range: $0.range) }
        guard textView.shouldChangeText(inRanges: ranges, replacementStrings: ascending.map(\.replacement)) else { return false }
        // One storage edit, but each caret's edit reaches the folds on its own.
        textView.buffer.performBatch(batch.edits.map {
            LeoLineEdit(range: $0.range.location..<NSMaxRange($0.range), replacement: $0.replacement)
        })
        textView.didChangeText()
        return true
    }

    // MARK: - Helpers

    private var liveCarets: LeoMultiSelection? {
        guard let stored, let textView, storedBuffer === textView.buffer else { return nil }
        return stored
    }

    private var appKitRanges: [NSRange] {
        textView?.selectedRanges.map(\.rangeValue).filter { $0.location != NSNotFound } ?? []
    }

    private var isReplayingUndo: Bool {
        guard let undoManager = textView?.buffer.undoManager else { return false }
        return undoManager.isUndoing || undoManager.isRedoing
    }

    /// An undo or redo ended. If it moved AppKit's selection and no caret
    /// step followed (a single-caret edit's undo), AppKit's selection wins.
    private func replayDidEnd(_ undoManager: ObjectIdentifier?) {
        guard replayMovedSelection, let textView, undoManager == ObjectIdentifier(textView.buffer.undoManager) else { return }
        replayMovedSelection = false
        if let carets = liveCarets, Self.mirror(of: carets) != appKitRanges { stored = nil }
        selectionDidChange()
    }

    private func selectionDidChange() {
        caretOverlay.refresh()
        let count = cursorCount
        guard count != announcedCount else { return }
        announcedCount = count
        announce(count == 1 ? "1 cursor" : "\(count) cursors")
        onCursorCountChange?()
    }

    private func revealHiddenText(at caret: LeoCaret) {
        guard let textView, let stack = textView.viewStack, !stack.projection.hiddenRanges.isEmpty else { return }
        let index = textView.lineIndex
        let lines = index.line(at: caret.lower)...index.line(at: max(caret.lower, caret.upper - 1))
        guard !stack.projection.hiddenRanges(intersecting: lines).isEmpty else { return }
        // ⌘D is a jump: it opens the folds holding the match (decision 3).
        stack.revealHidden(touching: lines, reason: .selection(isUserMove: false))
    }

    func scrollToPrimary() {
        guard let textView else { return }
        textView.scrollRangeToVisible(selection.primary.range)
    }

    private func syncing<T>(_ body: () -> T) -> T {
        let wasSyncing = isSyncing
        isSyncing = true
        defer { isSyncing = wasSyncing }
        return body()
    }

    /// What AppKit holds for `selection`: every non-empty range, or the
    /// primary when every caret is empty (AppKit keeps one empty range only).
    static func mirror(of selection: LeoMultiSelection) -> [NSRange] {
        let nonEmpty = selection.carets.filter { !$0.isEmpty }.map(\.range)
        return nonEmpty.isEmpty ? [selection.primary.range] : nonEmpty
    }

    static func selection(from ranges: [NSRange]) -> LeoMultiSelection {
        LeoMultiSelection(ranges.map { LeoCaret(anchor: $0.location, head: NSMaxRange($0)) })
    }

    static func clamped(_ selection: LeoMultiSelection, to length: Int) -> LeoMultiSelection {
        let clamp = { (offset: Int) in min(max(offset, 0), length) }
        guard selection.carets.contains(where: { $0.lower < 0 || $0.upper > length }) else { return selection }
        let carets = selection.carets.map { LeoCaret(anchor: clamp($0.anchor), head: clamp($0.head), goalX: $0.goalX) }
        return LeoMultiSelection(carets, primary: carets[selection.primaryIndex])
    }
}

/// One batch's caret steps on the undo stack. Each step applies its carets
/// and registers its mirror image, so undo and redo both end with the carets
/// set after the text. A target per batch, so a refused batch's step can be
/// removed alone.
@MainActor
private final class LeoCaretUndoSteps {
    weak var controller: LeoMultiCursorController?
    /// The document the carets belong to: undone from another view after
    /// this one moved to another file, they are not applied.
    weak var buffer: LeoEditorBuffer?

    init(controller: LeoMultiCursorController, buffer: LeoEditorBuffer) {
        self.controller = controller
        self.buffer = buffer
    }

    /// The closure holds the steps (the undo manager doesn't keep its target).
    func register(apply: LeoMultiSelection?, next: LeoMultiSelection?) {
        guard let undoManager = buffer?.undoManager else { return }
        undoManager.registerUndo(withTarget: self) { [self] _ in
            MainActor.assumeIsolated {
                if let apply, let controller, controller.isShowing(buffer) {
                    controller.setSelection(apply)
                }
                register(apply: next, next: apply)
            }
        }
    }
}

extension LeoMultiCursorController {
    /// Whether this controller's view shows `buffer`.
    fileprivate func isShowing(_ buffer: LeoEditorBuffer?) -> Bool {
        guard let buffer, let textView else { return false }
        return textView.buffer === buffer
    }
}
