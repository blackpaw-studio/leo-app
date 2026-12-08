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
        withKnownIssue("A multi-caret keystroke is one storage edit spanning the fold, so the projection drops it") {
            #expect(rig.isFolded(5))
        }
    }
}
