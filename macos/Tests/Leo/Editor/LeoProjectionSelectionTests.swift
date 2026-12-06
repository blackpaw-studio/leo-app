import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// A selection end never rests inside text a placeholder row hides: it
/// snaps to the edge of the hidden range, so an edit made through the
/// selection never takes hidden characters with it.
@MainActor
struct LeoProjectionSelectionTests {
    private typealias Rig = LeoProjectionTestRig

    private static let fold = LeoTextProjection([.hidden(lines: 5..<50, placeholder: "Show 45 unchanged lines")])

    /// Caret on line 4, column 3; Shift-Down onto the row standing for lines
    /// 5 to 49; Delete. Line 5, which the row hid, keeps every character.
    @Test func shiftDownOntoAPlaceholderThenDeleteKeepsTheHiddenLine() {
        let text = Rig.numbered(100)
        let rig = Rig(LeoEditorBuffer(text: text))
        defer { rig.close() }
        rig.stack.apply(Self.fold)
        rig.layOut()
        let anchor = rig.start(ofLine: 4) + 3
        let line5 = rig.start(ofLine: 5)
        rig.textView.setSelectedRange(NSRange(location: anchor, length: 0))

        rig.textView.moveDownAndModifySelection(nil)
        let selection = rig.textView.selectedRange()
        rig.textView.deleteBackward(nil)

        #expect(selection == NSRange(location: anchor, length: line5 - anchor))
        #expect(rig.textView.string == (text as NSString).replacingCharacters(in: selection, with: ""))
        #expect(rig.textView.string.contains("\nlinline 5\nline 6\n"))
    }

    /// From below: Shift-Up from line 50, column 3, onto the row selects
    /// back to line 50's start, not into the hidden lines.
    @Test func shiftUpOntoAPlaceholderThenDeleteKeepsTheHiddenLines() {
        let text = Rig.numbered(100)
        let rig = Rig(LeoEditorBuffer(text: text))
        defer { rig.close() }
        rig.stack.apply(Self.fold)
        rig.layOut()
        let line50 = rig.start(ofLine: 50)
        rig.textView.setSelectedRange(NSRange(location: line50 + 3, length: 0))

        rig.textView.moveUpAndModifySelection(nil)
        let selection = rig.textView.selectedRange()
        rig.textView.deleteBackward(nil)

        #expect(selection == NSRange(location: line50, length: 3))
        #expect(rig.textView.string == (text as NSString).replacingCharacters(in: selection, with: ""))
    }

    /// An owner that keeps the range hidden: a caret moved onto the row at
    /// column 3 rests at the row's start, so typing lands beside the hidden
    /// text, never inside it.
    @Test func aCaretOnAKeptPlaceholderRestsAtItsStart() {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(100)))
        defer { rig.close() }
        rig.stack.onRevealHidden = { _ in }
        rig.stack.apply(Self.fold)
        rig.layOut()
        rig.textView.setSelectedRange(NSRange(location: rig.start(ofLine: 4) + 3, length: 0))

        rig.textView.moveDown(nil)

        #expect(rig.textView.selectedRange() == NSRange(location: rig.start(ofLine: 5), length: 0))
        #expect(rig.stack.projection == Self.fold)
    }
}
