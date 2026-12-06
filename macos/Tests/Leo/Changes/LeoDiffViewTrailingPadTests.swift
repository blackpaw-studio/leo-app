import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The rows after a side's last line that the other side still has lines
/// on: hatched like every other pad.
@MainActor
struct LeoDiffViewTrailingPadTests {
    @Test func trailingPadIsHatched() async throws {
        let rig = LeoDiffViewRig(size: NSSize(width: 1000, height: 420))
        defer { Task { await rig.close() } }
        // The new text adds five lines at the end: the old side pads five rows.
        rig.controller.show(LeoDiffFixtures.content())
        let new = try #require(rig.controller.newSide)
        let old = try #require(rig.controller.oldSide)
        rig.layOut()
        rig.scroll(new, toY: new.textView.frame.height)

        let lastOld = LeoDiffFixtures.oldLines.count - 1
        let lastTop = try #require(rig.offsetFromTop(old, line: lastOld))
        let clip = old.scrollView.contentView
        let hatched = rig.descendants(of: old.textView)
            .filter { $0 is LeoDiffPadView && !$0.isHiddenOrHasHiddenAncestor }
            .map { $0.convert($0.bounds, to: clip).offsetBy(dx: 0, dy: -clip.bounds.minY) }
        let trailing = try #require(hatched.first { abs($0.minY - (lastTop + old.lineHeight)) <= 1 }, "pads at \(hatched)")
        #expect(abs(trailing.height - 5 * old.lineHeight) <= 1)
    }
}
