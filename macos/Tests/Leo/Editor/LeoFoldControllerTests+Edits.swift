import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// Folds across edits and parses: the controller never says "folded" while
/// the text shows, and a fold never comes to hide lines nobody folded.
extension LeoFoldControllerTests {
    /// Edit inside a block, fold over it, undo while folded: the text is
    /// exactly as before and no hidden line is drawn.
    @Test func editFoldUndoIsExact() async {
        let rig = LeoFoldTestRig()
        defer { rig.close() }
        rig.buffer.undoManager.groupsByEvent = false
        rig.textView.setSelectedRange(NSRange(location: rig.end(ofLine: 7), length: 0))
        rig.buffer.undoManager.beginUndoGrouping()
        rig.textView.insertText("X", replacementRange: NSRange(location: NSNotFound, length: 0))
        rig.buffer.undoManager.endUndoGrouping()
        await rig.controller.fold(at: 5)
        #expect(rig.hiddenLines == [6..<10])

        rig.textView.undo(nil)
        await LeoFoldTestRig.mainQueueTurns()
        rig.view.layOut()

        #expect(rig.buffer.text == LeoFoldTestRig.text)
        #expect(rig.hiddenLinesDrawn.isEmpty)
        #expect(rig.isFolded(5) == (rig.hiddenLines == [6..<10]))
    }

    /// Return at the end of a header takes the fold off it (the projection
    /// drops it on its own): the model says unfolded and the body shows.
    @Test func returnAtHeaderEndUnfoldsAndShowsBody() async {
        let rig = LeoFoldTestRig()
        defer { rig.close() }
        await rig.controller.fold(at: 2)
        #expect(rig.hiddenLines == [3..<5])
        rig.textView.setSelectedRange(NSRange(location: rig.end(ofLine: 2), length: 0))

        rig.textView.insertNewline(nil)
        await LeoFoldTestRig.mainQueueTurns()
        rig.view.layOut()

        #expect(rig.controller.model.folded.isEmpty)
        #expect(rig.hiddenLines.isEmpty)
        let drawn = Set(rig.view.visibleFragments.map(\.line))
        #expect(drawn.isSuperset(of: [4, 5]), "the old body (now lines 4–5) is laid out")
        #expect(!(rig.view.fragment(ofLine: 2) is LeoFoldPillFragment))
    }

    /// Deleting the header line (the projection drops the fold with it).
    @Test func deletingHeaderLineUnfoldsAndShowsBody() async {
        let rig = LeoFoldTestRig()
        defer { rig.close() }
        await rig.controller.fold(at: 5)
        #expect(rig.hiddenLines == [6..<10])
        rig.view.selectLine(5)

        rig.textView.deleteBackward(nil)
        await LeoFoldTestRig.mainQueueTurns()
        rig.view.layOut()

        #expect(rig.controller.model.folded.isEmpty)
        #expect(rig.hiddenLines.isEmpty)
        #expect(Set(rig.view.visibleFragments.map(\.line)).isSuperset(of: [5, 6, 7, 8]))
    }

    /// Lines typed above a fold move it with its text.
    @Test func linesAddedAboveMoveTheFold() async {
        let rig = LeoFoldTestRig()
        defer { rig.close() }
        await rig.controller.fold(at: 5)
        rig.textView.setSelectedRange(NSRange(location: 0, length: 0))

        rig.textView.insertText("// one\n// two\n", replacementRange: NSRange(location: NSNotFound, length: 0))
        rig.view.layOut()

        #expect(rig.isFolded(7))
        #expect(rig.hiddenLines == [8..<12])
        #expect(rig.view.fragment(ofLine: 7) is LeoFoldPillFragment)
        #expect(rig.hiddenLinesDrawn.isEmpty)
    }

    /// A parse that finds a folded block changed shape opens it (it would
    /// otherwise hide lines nobody folded); one with the same lines stays.
    @Test func reparseOpensAFoldWhoseBlockChangedShape() async {
        let rig = LeoFoldTestRig()
        defer { rig.close() }
        await rig.controller.fold(at: 2)
        await rig.controller.fold(at: 5)
        rig.parse.result = .init(ranges: [
            LeoFoldRange.make(startLine: 2, endLine: 4, closingLineText: "    }")!,
            LeoFoldRange.make(startLine: 5, endLine: 11, closingLineText: "}")!,
        ], isStale: false)

        await rig.controller.refreshRanges()

        #expect(rig.isFolded(2))
        #expect(!rig.isFolded(5))
        #expect(rig.hiddenLines == [3..<5])
    }

    /// An edit asks the parse again once typing pauses; a stale answer is
    /// not used, and the next pause asks again.
    @Test func aPauseAfterAnEditRefreshesRangesAndAStaleAnswerAsksAgain() async {
        let rig = LeoFoldTestRig()
        defer { rig.close() }
        await rig.controller.fold(at: 2)
        let asked = rig.parse.queries
        rig.parse.result = .init(ranges: [], isStale: true)

        rig.textView.setSelectedRange(NSRange(location: rig.buffer.lineIndex.length, length: 0))
        rig.textView.insertText("\nlet c = 2 {\n    x\n}", replacementRange: NSRange(location: NSNotFound, length: 0))
        await LeoFoldTestRig.mainQueueTurns()
        #expect(rig.parse.queries == asked, "nothing is asked before the pause")
        #expect(rig.pause.pending == 1)

        rig.pause.pass()
        await LeoFoldTestRig.mainQueueTurns()
        #expect(rig.parse.queries == asked + 1)
        #expect(rig.isFolded(2), "a stale answer changes nothing")
        #expect(rig.pause.pending == 1, "and asks again after the next pause")

        rig.parse.result = .init(ranges: LeoFoldTestRig.ranges + [LeoFoldRange.make(startLine: 13, endLine: 15, closingLineText: "}")!], isStale: false)
        rig.pause.pass()
        await LeoFoldTestRig.mainQueueTurns()
        #expect(rig.parse.queries == asked + 2)
        #expect(rig.controller.model.ranges.map(\.startLine) == [1, 2, 5, 13])
        #expect(rig.isFolded(2))
    }
}
