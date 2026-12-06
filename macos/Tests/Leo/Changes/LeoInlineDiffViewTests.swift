import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The inline diff view: the removed and added lines in one read-only stack,
/// numbered per version, hosted by the side-by-side controller's body.
@MainActor
struct LeoInlineDiffViewTests {
    /// Layout sums of whole-point heights in floats; never a line's worth.
    private static let tolerance: CGFloat = 1

    private static func inlineRig(
        height: CGFloat = 320, collapses: Bool = true
    ) -> (rig: LeoDiffViewRig, inline: LeoInlineDiffViewController) {
        let rig = LeoDiffViewRig(size: NSSize(width: 1000, height: height))
        rig.controller.collapsesUnchanged = collapses
        rig.controller.show(LeoDiffFixtures.content())
        rig.controller.setViewMode(.inline)
        layOut(rig)
        return (rig, rig.controller.inline)
    }

    private static func layOut(_ rig: LeoDiffViewRig) {
        rig.controller.view.layoutSubtreeIfNeeded()
        rig.controller.inline.side?.textView.textLayoutManager?.textViewportLayoutController.layoutViewport()
        rig.controller.view.layoutSubtreeIfNeeded()
    }

    @Test func readOnly() throws {
        let (rig, inline) = Self.inlineRig()
        defer { Task { await rig.close() } }
        let side = try #require(inline.side)
        let text = try #require(inline.document?.text)
        #expect(!side.textView.isEditable)
        // Typing reaches nothing: the stack's text is the synthesized one.
        side.textView.insertText("typed", replacementRange: NSRange(location: 0, length: 0))
        #expect(side.buffer.text == text)
        // The file the diff is of is untouched, too.
        #expect(rig.controller.content?.oldText == LeoDiffFixtures.old)
    }

    @Test func twoColumnGutter() throws {
        let (rig, inline) = Self.inlineRig(collapses: false)
        defer { Task { await rig.close() } }
        let document = try #require(inline.document)
        let side = try #require(inline.side)

        // A removed line shows its old number alone, an added one its new alone, context both.
        let removed = try #require(document.lines.firstIndex { $0.kind == .removed })
        let added = try #require(document.lines.firstIndex { $0.kind == .added })
        let context = try #require(document.lines.firstIndex { $0.kind == .context })
        #expect(inline.oldNumbers.number(removed) == document.lines[removed].oldNumber)
        #expect(inline.newNumbers.number(removed) == nil)
        #expect(inline.oldNumbers.number(added) == nil)
        #expect(inline.newNumbers.number(added) == document.lines[added].newNumber)
        #expect(inline.oldNumbers.number(context) != nil && inline.newNumbers.number(context) != nil)
        // Each column fits its version's last line.
        #expect(inline.oldNumbers.maximum == LeoDiffFixtures.oldLines.count)
        #expect(inline.newNumbers.maximum == LeoDiffFixtures.newLines.count)

        // The gutter is exactly its lanes: both number columns, the band and the markers.
        #expect(side.gutter.bounds.width == side.gutter.fittingWidth)
        #expect(side.gutter.fittingWidth >= inline.oldNumbers.width + inline.newNumbers.width + LeoDiffMarkerLane.laneWidth)
    }

    @Test func theGutterFitsEachFileShown() throws {
        let rig = LeoDiffViewRig(size: NSSize(width: 1000, height: 320))
        defer { Task { await rig.close() } }
        rig.controller.setViewMode(.inline)
        func lines(_ count: Int, changing line: Int) -> (old: String, new: String) {
            let old = (1...count).map { "let value\($0) = \($0)" }
            var new = old
            new[line] = "let changed = true"
            return (LeoDiffFixtures.text(old), LeoDiffFixtures.text(new))
        }
        for count in [10, 12_000, 10] {
            let texts = lines(count, changing: 5)
            rig.controller.show(LeoDiffFixtures.content(old: texts.old, new: texts.new))
            Self.layOut(rig)
            let gutter = try #require(rig.controller.inline.side?.gutter)
            #expect(gutter.bounds.width == gutter.fittingWidth, "\(count) lines: \(gutter.bounds.width) vs \(gutter.fittingWidth)")
            #expect(rig.controller.inline.newNumbers.maximum == count, "\(count) lines")
        }
    }

    @Test func toggleKeepsCurrentHunk() throws {
        let (rig, inline) = Self.inlineRig(height: 260, collapses: false)
        defer { Task { await rig.close() } }
        let controller = rig.controller

        // Side by side, at hunk 2.
        controller.setViewMode(.sideBySide)
        rig.layOut()
        controller.showHunk(2)
        rig.layOut()
        #expect(controller.currentHunk == 2, "side by side, shown at hunk 2: top \(controller.newSide?.scrollView.contentView.bounds.minY ?? -1) doc \(controller.newSide?.textView.frame.height ?? -1) offsets \((0..<4).map { controller.newSide?.offsetFromTop(ofLine: controller.layout?.hunkAnchors[$0].new ?? 0) ?? -99 })")

        controller.setViewMode(.inline)
        Self.layOut(rig)
        #expect(controller.currentHunk == 2, "inline after toggle, top \(inline.side?.scrollView.contentView.bounds.minY ?? -1)")
        let side = try #require(inline.side)
        let line = try #require(inline.document?.hunkLines[2])
        let offset = try #require(side.offsetFromTop(ofLine: line))
        #expect(abs(offset - LeoDiffViewController.Metrics.standard.headerHeight) <= Self.tolerance, "hunk 2 at \(offset)")

        controller.setViewMode(.sideBySide)
        rig.layOut()
        #expect(controller.currentHunk == 2, "side by side after toggling back")
        let new = try #require(controller.newSide)
        let anchor = try #require(controller.layout?.hunkAnchors[2].new)
        let back = try #require(new.offsetFromTop(ofLine: anchor))
        #expect(abs(back - LeoDiffViewController.Metrics.standard.headerHeight) <= Self.tolerance, "back at \(back)")
    }
}
