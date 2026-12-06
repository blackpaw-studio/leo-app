import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A collapsed unchanged run is one row across both sides (05a): a chevron
/// and "Show N unchanged lines", a button that expands the run.
@MainActor
struct LeoDiffViewRegionRowTests {
    @Test func collapsedRunIsOneFullWidthButton() async throws {
        let rig = LeoDiffViewRig(size: NSSize(width: 1000, height: 420))
        defer { Task { await rig.close() } }
        rig.controller.show(LeoDiffFixtures.content())
        rig.layOut()
        let old = try #require(rig.controller.oldSide)
        let new = try #require(rig.controller.newSide)
        let layout = try #require(rig.controller.layout)
        // The run between the first two hunks.
        let region = try #require(layout.regions.first { $0.isCollapsed && $0.old.lowerBound > 0 })
        let label = "Show \(region.old.count) unchanged lines"
        let rows = rig.descendants().filter { $0.accessibilityRole() == .button && $0.accessibilityLabel() == label }
        try #require(rows.count == 1, "one row button, found \(rows.count)")
        let row = rows[0]
        #expect(!row.isHiddenOrHasHiddenAncestor)

        // Across the whole diff, over the placeholder row on both sides.
        let frame = row.convert(row.bounds, to: rig.controller.view)
        #expect(abs(frame.width - rig.controller.view.bounds.width) <= 1)
        for (side, line) in [(old, region.old.lowerBound), (new, region.new.lowerBound)] {
            let top = try #require(rig.offsetFromTop(side, line: line))
            let clip = side.scrollView.contentView
            let rowTop = rig.controller.view.convert(frame, to: clip).minY - clip.bounds.minY
            #expect(abs(rowTop - top) <= 1, "\(side.side): row at \(rowTop), placeholder at \(top)")
        }
        // The side pills aren't announced again beside the row.
        #expect(old.textView.accessibilityChildren()?.contains { $0 is LeoPillAccessibilityElement } != true)

        // Pressing it expands the run on both sides.
        #expect(row.accessibilityPerformPress())
        #expect(rig.controller.layout?.regions.first { $0.id == region.id }?.isCollapsed == false)
    }

    /// Hunk headers and Show rows sit in a layer over both sides; it stops
    /// above the horizontal scrollers, so no row ever draws over one.
    @Test func headersNeverCoverTheHorizontalScrollers() async throws {
        let rig = LeoDiffViewRig(size: NSSize(width: 1000, height: 420))
        defer { Task { await rig.close() } }
        // One line far wider than either side: both get a horizontal scroller.
        let wide = "let wide = \"" + String(repeating: "w", count: 400) + "\""
        var oldLines = LeoDiffFixtures.oldLines
        oldLines[2] = wide
        var newLines = LeoDiffFixtures.newLines
        newLines[2] = wide
        rig.controller.show(LeoDiffFixtures.content(old: LeoDiffFixtures.text(oldLines), new: LeoDiffFixtures.text(newLines)))
        rig.layOut()

        let layer = try #require(rig.controller.hunkHeaderView(at: 0)?.superview)
        let layerFrame = layer.convert(layer.bounds, to: nil)
        for side in [rig.controller.oldSide, rig.controller.newSide].compactMap({ $0 }) {
            let scroller = try #require(side.scrollView.horizontalScroller)
            try #require(!scroller.isHidden, "\(side.side) shows a horizontal scroller")
            let scrollerFrame = scroller.convert(scroller.bounds, to: nil)
            #expect(!layerFrame.intersects(scrollerFrame), "\(side.side): header layer \(layerFrame) over scroller \(scrollerFrame)")
        }
    }
}
