import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// Carets move by TextKit's layout (engine M2, step 8): a line above or
/// below is a line on screen, so a fold's hidden lines are skipped, and the
/// goal x survives a short line.
@MainActor
struct LeoMultiCursorNavigatorTests {
    private static func lines(_ selection: LeoMultiSelection, in buffer: LeoEditorBuffer) -> [Int] {
        selection.carets.map { buffer.lineIndex.line(at: $0.head) }
    }

    @Test func addAboveFromBelowAFoldLandsOnItsHeader() async throws {
        let rig = LeoFoldTestRig()
        defer { rig.close() }
        rig.textView.isMultiCursorEnabled = true
        let carets = try #require(rig.textView.multiCursor)
        await rig.controller.fold(at: 5)
        rig.view.layOut()
        carets.setSelection(LeoMultiSelection(caretAt: rig.start(ofLine: 10) + 4))

        carets.addCaret(.above)

        #expect(Self.lines(carets.selection, in: rig.buffer) == [5, 10])
        #expect(carets.selection.primary.head == rig.start(ofLine: 5) + 4)
        #expect(rig.isFolded(5))
    }

    @Test func addAboveKeepsTheGoalAcrossAShortLine() throws {
        let rig = LeoProjectionTestRig(LeoEditorBuffer(text: "abcdef\nab\nabcdef"))
        defer { rig.close() }
        rig.textView.isMultiCursorEnabled = true
        let carets = try #require(rig.textView.multiCursor)
        carets.setSelection(LeoMultiSelection(caretAt: 15))

        carets.addCaret(.above)
        #expect(carets.selection.carets.map(\.head) == [9, 15], "line 1 is two characters: its end")

        carets.addCaret(.above)
        #expect(carets.selection.carets.map(\.head) == [5, 9, 15], "back at column 5 on line 0")
    }

    @Test func addAboveAtTheFirstLineIsANoOp() throws {
        let rig = LeoProjectionTestRig(LeoEditorBuffer(text: "abc\ndef"))
        defer { rig.close() }
        rig.textView.isMultiCursorEnabled = true
        let carets = try #require(rig.textView.multiCursor)
        carets.setSelection(LeoMultiSelection(caretAt: 1))

        carets.addCaret(.above)
        #expect(carets.selection.carets.map(\.head) == [1])

        carets.setSelection(LeoMultiSelection(caretAt: 5))
        carets.addCaret(.below)
        #expect(carets.selection.carets.map(\.head) == [5])
    }

    @Test func downFromAFoldHeaderSkipsTheFold() async throws {
        let rig = LeoFoldTestRig()
        defer { rig.close() }
        rig.textView.isMultiCursorEnabled = true
        let carets = try #require(rig.textView.multiCursor)
        await rig.controller.fold(at: 5)
        rig.view.layOut()
        carets.setSelection(LeoMultiSelection([LeoCaret(rig.start(ofLine: 0) + 4), LeoCaret(rig.start(ofLine: 5) + 4)]))

        rig.textView.doCommand(by: #selector(NSResponder.moveDown(_:)))

        #expect(Self.lines(carets.selection, in: rig.buffer) == [1, 10])
        #expect(rig.isFolded(5))
    }
}
