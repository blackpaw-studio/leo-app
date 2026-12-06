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
