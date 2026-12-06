import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A long file, shown whole: TextKit estimates the heights it hasn't laid
/// out, so a jump far down must still leave both sides level.
@MainActor
struct LeoDiffViewLargeFileTests {
    static let lineCount = 5_000

    /// 5,000 lines with changes spread through: in-line edits, a block added
    /// (a pad on the old side) and one removed (a pad on the new side).
    static let texts: (old: String, new: String) = {
        let old = (1...lineCount).map { "let value\($0) = compute(\($0)) // unchanged" }
        var new = old
        for line in stride(from: 999, to: lineCount, by: 1_000) { new[line] = "let value\(line + 1) = faster(\(line + 1)) // changed" }
        new.removeSubrange(3_500...3_503)
        new.insert(contentsOf: (1...6).map { "let added\($0) = \($0)" }, at: 2_500)
        new.insert(contentsOf: (1...3).map { "let late\($0) = \($0)" }, at: 4_700)
        return (LeoDiffFixtures.text(old), LeoDiffFixtures.text(new))
    }()

    @Test func jumpsInALargeFileKeepPairsLevel() async throws {
        let rig = LeoDiffViewRig(size: NSSize(width: 1000, height: 420))
        defer { Task { await rig.close() } }
        rig.controller.collapsesUnchanged = false
        rig.controller.show(LeoDiffFixtures.content(old: Self.texts.old, new: Self.texts.new))
        rig.layOut()
        let hunks = rig.controller.hunks.count
        #expect(hunks >= 6)
        let new = try #require(rig.controller.newSide)
        let old = try #require(rig.controller.oldSide)

        // Straight to the last hunk.
        rig.controller.showHunk(hunks - 1)
        rig.layOut()
        #expect(try rig.expectPairsLevel("last hunk").all > 5)

        // The scroller dragged to the middle, then three quarters down on the old side.
        rig.scroll(new, toY: new.textView.frame.height / 2)
        #expect(try rig.expectPairsLevel("middle").all > 5)
        rig.scroll(old, toY: old.textView.frame.height * 0.75)
        #expect(try rig.expectPairsLevel("three quarters").all > 5)

        // And back up to a hunk above.
        rig.controller.showHunk(1)
        rig.layOut()
        #expect(try rig.expectPairsLevel("hunk 1").all > 5)
    }

    /// A level pass lays text out, and laying text out asks for a level pass:
    /// once nothing scrolls, the passes must stop, not run every turn.
    @Test func levelingSettlesWhenNothingScrolls() async throws {
        let rig = LeoDiffViewRig(size: NSSize(width: 1000, height: 420))
        defer { Task { await rig.close() } }
        rig.controller.collapsesUnchanged = false
        rig.controller.show(LeoDiffFixtures.content(old: Self.texts.old, new: Self.texts.new))
        rig.layOut()
        rig.controller.showHunk(rig.controller.hunks.count - 1)

        // A main-loop turn: the work queued so far runs, then the window
        // lays out what needs it.
        func idleTurn() async {
            await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
            rig.window.layoutIfNeeded()
            rig.window.displayIfNeeded()
        }
        for _ in 0..<Self.settlingTurns { await idleTurn() }
        let settled = rig.controller.levelPasses
        #expect(settled > 0, "the jump levelled the sides")
        for _ in 0..<Self.idleTurns { await idleTurn() }
        #expect(rig.controller.levelPasses == settled, "no level passes once nothing scrolls")
        #expect(try rig.expectPairsLevel("after idle turns").all > 5)
    }

    /// Turns a jump may take to settle (a pass or two to level, one to see
    /// nothing moved), then turns that must add none.
    static let settlingTurns = 4
    static let idleTurns = 10
}
