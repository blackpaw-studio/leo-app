import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// Folds and multi-cursor: a fold never leaves a caret in the text it hides.
extension LeoFoldControllerTests {
    /// Folding over a secondary caret moves it to the end of the fold's
    /// header line; the primary, outside the fold, stays. Typing then goes in
    /// at both visible places, never in the hidden lines, and the fold model
    /// agrees with what the view shows.
    @Test func foldOverSecondaryCaretMovesItToHeaderAndTypingStaysVisible() async throws {
        let rig = LeoFoldTestRig()
        defer { rig.close() }
        rig.textView.isMultiCursorEnabled = true
        let carets = try #require(rig.textView.multiCursor)
        let primary = rig.start(ofLine: 10) + 4
        carets.setSelection(LeoMultiSelection([LeoCaret(rig.start(ofLine: 7) + 4), LeoCaret(primary)]))
        let hiddenText = (6...9).map(rig.text(ofLine:))

        await rig.controller.fold(at: 5)

        #expect(rig.hiddenLines == [6..<10])
        #expect(carets.selection.carets.map(\.head) == [rig.end(ofLine: 5), primary])
        #expect(carets.selection.primary.head == primary)

        rig.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))

        #expect(rig.text(ofLine: 5) == "    func f() {x")
        #expect(rig.text(ofLine: 10) == "    xvar id: Int")
        #expect((6...9).map(rig.text(ofLine:)) == hiddenText)
        #expect(rig.isFolded(5) == (rig.hiddenLines == [6..<10]), "the model says folded only while the view hides it")
        // Each caret's edit reaches the fold on its own: neither touches it, so it stays.
        #expect(rig.isFolded(5))
        #expect(rig.hiddenLines == [6..<10])
    }

    /// Carets on both sides of a fold, neither touching it: a keystroke at
    /// both keeps the fold, and the hidden lines'
    /// text never changes.
    @Test func typingAtCaretsAroundAFoldKeepsIt() async throws {
        let rig = LeoFoldTestRig()
        defer { rig.close() }
        rig.textView.isMultiCursorEnabled = true
        let carets = try #require(rig.textView.multiCursor)
        await rig.controller.fold(at: 5)
        carets.setSelection(LeoMultiSelection([LeoCaret(rig.start(ofLine: 1)), LeoCaret(rig.start(ofLine: 10))]))
        let hiddenText = (6...9).map(rig.text(ofLine:))

        rig.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        await LeoFoldTestRig.mainQueueTurns()

        #expect(rig.isFolded(5))
        #expect(rig.hiddenLines == [6..<10])
        #expect((6...9).map(rig.text(ofLine:)) == hiddenText)
        #expect(carets.cursorCount == 2)
    }

    /// A keystroke at two carets with two folds between and around them:
    /// only the fold a caret's own edit touches opens.
    @Test func multiCaretEditOpensOnlyTheFoldItTouches() async throws {
        let rig = LeoFoldTestRig()
        defer { rig.close() }
        rig.textView.isMultiCursorEnabled = true
        let carets = try #require(rig.textView.multiCursor)
        await rig.controller.fold(at: 2)
        await rig.controller.fold(at: 5)
        #expect(rig.hiddenLines == [3..<5, 6..<10])
        carets.setSelection(LeoMultiSelection([LeoCaret(rig.end(ofLine: 2)), LeoCaret(rig.start(ofLine: 10))]))

        // At the header's end, forward delete joins the fold's first line: it opens.
        rig.textView.doCommand(by: #selector(NSResponder.deleteForward(_:)))
        await LeoFoldTestRig.mainQueueTurns()

        // The joined line moved `f()` up one: its fold is now on line 4, still folded.
        #expect(!rig.isFolded(2))
        #expect(rig.isFolded(4))
        #expect(rig.hiddenLines == [5..<9])
        #expect(rig.text(ofLine: 4) == "    func f() {")
    }
}
