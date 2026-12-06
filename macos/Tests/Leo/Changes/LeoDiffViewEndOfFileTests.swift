import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Room after a file's last line: a comment box below it opens on both
/// sides, where the comments step can place its box.
@MainActor
struct LeoDiffViewEndOfFileTests {
    @Test func commentOnTheLastLineHasAGapFrameOnBothSides() async throws {
        let rig = LeoDiffViewRig(size: NSSize(width: 1000, height: 420))
        defer { Task { await rig.close() } }
        rig.controller.show(LeoDiffFixtures.content())
        let new = try #require(rig.controller.newSide)
        let old = try #require(rig.controller.oldSide)
        let last = LeoDiffFixtures.newLines.count - 1
        rig.controller.setCommentGaps([LeoSideBySideLayout.Comment(id: "eof", side: .new, line: last, height: 80)])
        rig.layOut()
        rig.scroll(new, toY: new.textView.frame.height)

        try rig.expectPairsLevel("at the bottom")
        let id = LeoSideBySideLayout.commentGapID("eof")
        let newGap = try #require(new.gapFrames(in: rig.controller.view)[id], "new side")
        let oldGap = try #require(old.gapFrames(in: rig.controller.view)[id], "old side")
        #expect(abs(newGap.minY - oldGap.minY) <= 1, "level: new \(newGap), old \(oldGap)")
        #expect(abs(newGap.height - 80) <= 1 && abs(oldGap.height - 80) <= 1, "height: new \(newGap), old \(oldGap)")
        // It starts just under the last line's row.
        let lastTop = try #require(rig.offsetFromTop(new, line: last))
        let clip = new.scrollView.contentView
        let gapTop = rig.controller.view.convert(newGap, to: clip).minY - clip.bounds.minY
        #expect(abs(gapTop - (lastTop + new.lineHeight)) <= 1, "gap at \(gapTop), last line at \(lastTop)")
    }
}
