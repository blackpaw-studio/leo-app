import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// Undo and redo are edits like any other: a fold never ends up hiding
/// characters other than the ones it hid before the edit, in the view that
/// edits or the other one.
@MainActor
struct LeoProjectionUndoTests {
    private typealias Rig = LeoProjectionTestRig

    private static let fold = LeoTextProjection([.hidden(lines: 5..<50, placeholder: "Show 45 unchanged lines")])

    /// The text of `lines`, each with its line break.
    private static func lines(_ lines: Range<Int>) -> [String] {
        [lines.map { "line \($0)\n" }.joined()]
    }

    /// Two views of one buffer, both folded; edits are grouped one undo step each.
    private static func folded() -> (LeoEditorBuffer, Rig, Rig) {
        let buffer = LeoEditorBuffer(text: Rig.numbered(100))
        buffer.undoManager.groupsByEvent = false
        let a = Rig(buffer)
        let b = Rig(buffer)
        a.stack.apply(fold)
        b.stack.apply(fold)
        return (buffer, a, b)
    }

    private static func step(_ buffer: LeoEditorBuffer, _ edit: () -> Void) {
        buffer.undoManager.beginUndoGrouping()
        edit()
        buffer.undoManager.endUndoGrouping()
    }

    @Test func undoAndRedoOfAWholeLineDeleteAboveAFold() {
        let (buffer, a, b) = Self.folded()
        defer { a.close(); b.close() }
        let hidden = Self.lines(5..<50)

        Self.step(buffer) {
            a.selectLine(4)
            a.textView.deleteBackward(nil)
        }
        #expect(a.hiddenText == hidden && b.hiddenText == hidden)

        a.textView.undo(nil)
        #expect(buffer.text == Rig.numbered(100))
        #expect(a.hiddenText == hidden && b.hiddenText == hidden)

        a.textView.redo(nil)
        #expect(a.hiddenText == hidden && b.hiddenText == hidden)
    }

    /// Whatever TextKit settles on a turn after the undo or redo (a selection
    /// put down mid-edit is looked at again on the next main-queue turn) must
    /// not open the fold either, and the caret stays out of hidden text.
    @Test func theFoldStaysShutOnTheTurnsAfterAnUndoAndARedo() async {
        let (buffer, a, b) = Self.folded()
        defer { a.close(); b.close() }
        let hidden = Self.lines(5..<50)

        Self.step(buffer) {
            a.selectLine(4)
            a.textView.deleteBackward(nil)
        }

        a.textView.undo(nil)
        await Self.mainQueueTurns()
        #expect(a.hiddenText == hidden && b.hiddenText == hidden)
        #expect(a.stack.snappedOutOfHiddenText(a.textView.selectedRange()) == a.textView.selectedRange())

        a.textView.redo(nil)
        await Self.mainQueueTurns()
        #expect(a.hiddenText == hidden && b.hiddenText == hidden)
        #expect(a.stack.snappedOutOfHiddenText(a.textView.selectedRange()) == a.textView.selectedRange())
    }

    /// The other view's caret rests on the fold's row (its owner keeps the
    /// fold shut): the editing view's undo and redo move that caret with the
    /// text, and the fold stays shut there too once the queue has turned.
    @Test func theOtherViewsFoldStaysShutWithItsCaretOnTheRow() async {
        let (buffer, a, b) = Self.folded()
        defer { a.close(); b.close() }
        b.stack.onRevealHidden = { _ in }
        let hidden = Self.lines(5..<50)
        b.textView.setSelectedRange(NSRange(location: b.start(ofLine: 5), length: 0))

        Self.step(buffer) {
            a.selectLine(4)
            a.textView.deleteBackward(nil)
        }
        await Self.mainQueueTurns()
        #expect(a.hiddenText == hidden && b.hiddenText == hidden)

        a.textView.undo(nil)
        await Self.mainQueueTurns()
        #expect(a.hiddenText == hidden && b.hiddenText == hidden)
        #expect(b.stack.snappedOutOfHiddenText(b.textView.selectedRange()) == b.textView.selectedRange())

        a.textView.redo(nil)
        await Self.mainQueueTurns()
        #expect(a.hiddenText == hidden && b.hiddenText == hidden)
        #expect(b.stack.snappedOutOfHiddenText(b.textView.selectedRange()) == b.textView.selectedRange())
    }

    /// Undoes a step whose own work settles `selection` in `view` while the
    /// storage is mid-edit (as AppKit's fix-up of the selection can on macOS
    /// 26.x, from inside processEditing): the settle waits for the edit and
    /// runs again on a later main-queue turn, when the undo has finished.
    private static func undoSettling(_ selection: NSRange, in view: Rig, of buffer: LeoEditorBuffer) {
        step(buffer) {
            buffer.undoManager.registerUndo(withTarget: buffer) { buffer in
                buffer.textStorage.beginEditing()
                buffer.textStorage.edited(.editedAttributes, range: NSRange(location: 0, length: 1), changeInLength: 0)
                view.textView.setSelectedRange(selection)
                buffer.textStorage.endEditing()
            }
        }
        buffer.undoManager.undo()
    }

    /// A caret settled on the fold's row by an undo that is mid-edit: the
    /// settle that waits for the edit is still the undo's, so it never opens
    /// the fold.
    @Test func aSettleDeferredByAnUndoMidEditNeverOpensTheFold() async {
        let (buffer, a, b) = Self.folded()
        defer { a.close(); b.close() }
        let hidden = Self.lines(5..<50)

        Self.undoSettling(NSRange(location: a.start(ofLine: 5), length: 0), in: a, of: buffer)
        #expect(a.hiddenText == hidden)
        await Self.mainQueueTurns()

        #expect(a.hiddenText == hidden && b.hiddenText == hidden)
    }

    /// The same deferred settle still moves a selection end that is inside
    /// hidden text to the fold's edge.
    @Test func aSettleDeferredByAnUndoMidEditStillSnapsOutOfHiddenText() async {
        let (buffer, a, b) = Self.folded()
        defer { a.close(); b.close() }
        let inside = NSRange(location: a.start(ofLine: 4) + 3, length: a.start(ofLine: 7) + 2 - (a.start(ofLine: 4) + 3))

        Self.undoSettling(inside, in: a, of: buffer)
        await Self.mainQueueTurns()

        let selection = a.textView.selectedRange()
        #expect(selection == a.stack.snappedOutOfHiddenText(selection))
        #expect(selection != inside)
        #expect(a.hiddenText == Self.lines(5..<50))
    }

    /// Lets everything already queued on the main queue run, and what that
    /// queues in turn.
    private static func mainQueueTurns(_ count: Int = 3) async {
        for _ in 0..<count {
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        }
    }

    /// The fold's first line, deleted from a view without the fold: the rest
    /// stays hidden, and undo puts the line back outside it.
    @Test func undoAndRedoOfDeletingAFoldsFirstLineFromTheOtherView() {
        let buffer = LeoEditorBuffer(text: Rig.numbered(100))
        buffer.undoManager.groupsByEvent = false
        let a = Rig(buffer)
        let b = Rig(buffer)
        defer { a.close(); b.close() }
        b.stack.apply(Self.fold)

        Self.step(buffer) {
            a.selectLine(5)
            a.textView.deleteBackward(nil)
        }
        #expect(b.hiddenText == Self.lines(6..<50))

        a.textView.undo(nil)
        #expect(buffer.text == Rig.numbered(100))
        #expect(b.hiddenText == Self.lines(6..<50))

        a.textView.redo(nil)
        #expect(b.hiddenText == Self.lines(6..<50))
    }

    /// Return typed just above, just below, and at the start of the row
    /// standing for the fold: undone and redone, the fold hides what it hid.
    @Test(arguments: [4, 50, 5])
    func undoAndRedoOfANewLineNextToAPill(line: Int) {
        let (buffer, a, b) = Self.folded()
        defer { a.close(); b.close() }
        // An owner that keeps the fold: a caret put on the placeholder row
        // would otherwise reveal it before anything is typed.
        a.stack.onRevealHidden = { _ in }
        let hidden = Self.lines(5..<50)
        // Line 4 at its end; line 50 and the placeholder row at their start.
        let location = line == 4 ? a.start(ofLine: 5) - 1 : a.start(ofLine: line)

        Self.step(buffer) {
            a.textView.setSelectedRange(NSRange(location: location, length: 0))
            a.textView.insertText("\n", replacementRange: a.textView.selectedRange())
        }
        #expect(a.hiddenText == hidden && b.hiddenText == hidden)

        a.textView.undo(nil)
        #expect(buffer.text == Rig.numbered(100))
        #expect(a.hiddenText == hidden && b.hiddenText == hidden)

        a.textView.redo(nil)
        #expect(a.hiddenText == hidden && b.hiddenText == hidden)
    }
}
