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

    /// The empty line a final newline opens isn't a line of the diff: no
    /// number in either gutter (the old side's would sit inside its pad) and
    /// no band from the last added line spilling onto it.
    @Test func theLineAfterTheFinalNewlineIsNeitherNumberedNorBanded() async throws {
        let rig = LeoDiffViewRig(size: NSSize(width: 1000, height: 420))
        defer { Task { await rig.close() } }
        // The new side adds its last line: the old side pads beside it.
        rig.controller.show(LeoDiffFixtures.content(old: "alpha\nbeta\n", new: "alpha\nbeta\ngamma\n"))
        rig.layOut()
        let new = try #require(rig.controller.newSide)
        let old = try #require(rig.controller.oldSide)

        for side in [old, new] {
            let phantom = side.buffer.lineIndex.lineCount - 1
            let rows = side.gutter.visibleRows
            try #require(rows.contains { $0.line == phantom - 1 }, "\(side.side): the last line is on screen")
            #expect(!rows.contains { $0.line == phantom }, "\(side.side): the empty last line has no row")
        }

        // The added last line's band, in the gutter and behind the text, is one row tall.
        let last = new.buffer.lineIndex.lineCount - 2
        let row = try #require(new.gutter.visibleRows.first { $0.line == last })
        #expect(row.height <= new.lineHeight + Self.rowTolerance, "gutter row \(row.height)")
        let band = try #require(bandFragment(of: new, line: last))
        #expect(band.bandRect.height <= new.lineHeight + Self.rowTolerance, "band \(band.bandRect.height)")
    }

    /// Rows are pinned to the line height; layout may round a fraction of a point.
    static let rowTolerance: CGFloat = 0.5

    private func bandFragment(of side: LeoDiffSide, line: Int) -> LeoLineBandFragment? {
        guard let layoutManager = side.textView.textLayoutManager, let content = layoutManager.textContentManager,
              let offset = side.buffer.lineIndex.range(ofLine: line)?.lowerBound,
              let location = content.location(layoutManager.documentRange.location, offsetBy: offset) else { return nil }
        return layoutManager.textLayoutFragment(for: location) as? LeoLineBandFragment
    }
}
