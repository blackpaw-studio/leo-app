import CoreGraphics
import Foundation
import Testing

@testable import LeoKit

/// The side-by-side layout: the projections it makes put every pair of lines
/// at the same height, read back through `LeoTextProjection`'s own row and gap
/// queries rather than from how the layout built them.
struct LeoSideBySideLayoutTests {
    typealias Layout = LeoSideBySideLayout

    static let lineHeight: CGFloat = 16
    static let headerHeight: CGFloat = 28

    static func text(_ lines: [String]) -> String {
        lines.isEmpty ? "" : lines.joined(separator: "\n") + "\n"
    }

    static let oldLines = (1...60).map { "line \($0)" }

    /// Line 5 becomes three lines; 20–22 go; 35–37 become one; four lines are added at the end.
    static let newLines: [String] = {
        var lines = Array(oldLines)
        lines.append(contentsOf: (1...4).map { "tail \($0)" })
        lines.replaceSubrange(34...36, with: ["merged 35-37"])
        lines.removeSubrange(19...21)
        lines.replaceSubrange(4...4, with: ["five a", "five b", "five c"])
        return lines
    }()

    static func layout(
        old: [String] = oldLines, new: [String] = newLines, collapses: Bool = true, expanded: Set<Int> = [], comments: [Layout.Comment] = []
    ) throws -> (layout: Layout, hunks: [LeoHunk]) {
        guard case .hunks(let hunks) = try LeoHunkBuilder.hunks(old: text(old), new: text(new)) else {
            Issue.record("unexpected .tooLarge")
            throw CancellationError()
        }
        let options = Layout.Options(
            lineHeight: lineHeight, headerHeight: headerHeight, collapsesUnchanged: collapses, expanded: expanded, comments: comments)
        let layout = Layout(
            hunks: hunks, oldLineCount: Layout.gitLineCount(of: text(old)), newLineCount: Layout.gitLineCount(of: text(new)), options: options)
        return (layout, hunks)
    }

    /// Where `line`'s text starts: the rows above it, plus every gap above it
    /// and above each line before it.
    static func y(_ layout: Layout, _ side: Layout.Side, _ line: Int) -> CGFloat {
        let projection = layout.projection(side)
        return CGFloat(projection.displayRow(forLine: line)) * lineHeight + projection.gaps(in: 0..<(line + 1)).reduce(0) { $0 + $1.height }
    }

    static func isShown(_ projection: LeoTextProjection, _ line: Int) -> Bool {
        projection.role(ofLine: line) == .visible
    }

    // MARK: - Alignment

    @Test func equalDisplayHeightAtEveryAlignedLine() throws {
        let comments = [
            Layout.Comment(id: "on-added", side: .new, line: 5, height: 70),
            Layout.Comment(id: "on-removed", side: .old, line: 20, height: 44),
        ]
        let (layout, hunks) = try Self.layout(comments: comments)

        // Not vacuous: changed pairs and context pairs in every hunk.
        #expect(layout.pairs.contains { $0.isChange })
        #expect(layout.pairs.filter { !$0.isChange }.count > 10)
        for pair in layout.pairs {
            #expect(Self.y(layout, .old, pair.old) == Self.y(layout, .new, pair.new), "old \(pair.old) / new \(pair.new)")
        }
        // The placeholder rows sit level too.
        for region in layout.regions where region.isCollapsed {
            #expect(Self.y(layout, .old, region.old.lowerBound) == Self.y(layout, .new, region.new.lowerBound))
        }
        // Every hunk line shows on its side.
        for line in hunks.flatMap(\.lines) {
            switch line.kind {
            case .context:
                #expect(Self.isShown(layout.old, line.oldNumber! - 1) && Self.isShown(layout.new, line.newNumber! - 1))
            case .removed: #expect(Self.isShown(layout.old, line.oldNumber! - 1))
            case .added: #expect(Self.isShown(layout.new, line.newNumber! - 1))
            case .noNewlineMarker: break
            }
        }
        #expect(layout.height(.old) == layout.height(.new))
    }

    @Test func unchangedRunsCollapseBeyond3Context() throws {
        var new = Self.oldLines
        new[29] = "line 30 CHANGED"
        let (layout, _) = try Self.layout(new: new)

        // Line 30 (index 29) keeps 3 context lines on each side: 26...32.
        #expect(layout.old.hiddenRanges.map(\.lines) == [0..<26, 33..<60])
        #expect(layout.new.hiddenRanges.map(\.lines) == [0..<26, 33..<60])
        #expect(layout.old.hiddenRanges.map(\.placeholder) == ["Show 26 unchanged lines", "Show 27 unchanged lines"])
        for line in 26..<33 { #expect(Self.isShown(layout.old, line) && Self.isShown(layout.new, line)) }

        // A run of one line between hunks stays shown: its placeholder would cost as much.
        var close = Self.oldLines
        close[9] = "line 10 CHANGED"
        close[17] = "line 18 CHANGED"
        let (twoHunks, hunks) = try Self.layout(new: close)
        #expect(hunks.count == 2)
        #expect(Self.isShown(twoHunks.old, 13) && Self.isShown(twoHunks.new, 13))
        #expect(twoHunks.regions.first { $0.old == 13..<14 }?.isCollapsed == false)
    }

    @Test func expandRevealsBothSides() throws {
        let (collapsed, _) = try Self.layout()
        let between = try #require(collapsed.regions.first { $0.isCollapsed && $0.old.lowerBound > 0 })
        let others = collapsed.regions.filter { $0.isCollapsed && $0.id != between.id }
        #expect(!others.isEmpty)

        let (layout, _) = try Self.layout(expanded: [between.id])

        for line in between.old { #expect(Self.isShown(layout.old, line)) }
        for line in between.new { #expect(Self.isShown(layout.new, line)) }
        #expect(layout.regions.first { $0.id == between.id }?.isCollapsed == false)
        for region in others {
            #expect(layout.old.hiddenRanges.contains { $0.lines == region.old })
            #expect(layout.new.hiddenRanges.contains { $0.lines == region.new })
        }
        // Its lines are shown beside each other, level.
        let pairs = layout.pairs.filter { between.old.contains($0.old) }
        #expect(pairs.map(\.new) == Array(between.new))
        for pair in pairs { #expect(Self.y(layout, .old, pair.old) == Self.y(layout, .new, pair.new)) }
    }

    @Test func collapseOffShowsAll() throws {
        let (layout, _) = try Self.layout(collapses: false)

        #expect(layout.old.hiddenRanges.isEmpty)
        #expect(layout.new.hiddenRanges.isEmpty)
        #expect(!layout.regions.isEmpty)
        #expect(layout.regions.allSatisfy { !$0.isCollapsed })
        // Every unchanged line is paired with its counterpart.
        for region in layout.regions {
            #expect(layout.pairs.filter { region.old.contains($0.old) }.map(\.new) == Array(region.new))
        }
    }

    @Test func commentGapMirroredOnOtherSide() throws {
        // "five b" (new line 5) is an added line with no old line beside it.
        let onNew = Layout.Comment(id: "c1", side: .new, line: 5, height: 70)
        let onOld = Layout.Comment(id: "c2", side: .old, line: 20, height: 44)
        let (layout, _) = try Self.layout(comments: [onNew, onOld])
        let id1 = Layout.commentGapID("c1")
        let id2 = Layout.commentGapID("c2")

        // The box opens right below its line.
        #expect(layout.new.gaps(beforeLine: 6).contains { $0.id == id1 && $0.height == 70 })
        #expect(layout.old.gaps(beforeLine: 21).contains { $0.id == id2 && $0.height == 44 })
        // The other side opens the same height, once.
        #expect(layout.old.gaps.filter { $0.id == id1 }.map(\.height) == [70])
        #expect(layout.new.gaps.filter { $0.id == id2 }.map(\.height) == [44])
        // Lines below stay level.
        for pair in layout.pairs { #expect(Self.y(layout, .old, pair.old) == Self.y(layout, .new, pair.new)) }

        let (without, _) = try Self.layout()
        #expect(layout.height(.new) == without.height(.new) + 70 + 44)
    }

    @Test func headerGapOnBothSides() throws {
        let (layout, hunks) = try Self.layout()
        try #require(layout.hunkAnchors.count == hunks.count)
        for (index, hunk) in hunks.enumerated() {
            let id = Layout.headerGapID(index)
            let anchor = layout.hunkAnchors[index]
            #expect(anchor.old == hunk.oldStart - 1 && anchor.new == hunk.newStart - 1)
            #expect(layout.old.gaps(beforeLine: anchor.old).contains { $0.id == id && $0.height == Self.headerHeight })
            #expect(layout.new.gaps(beforeLine: anchor.new).contains { $0.id == id && $0.height == Self.headerHeight })
        }

        // An added file: the empty old side keeps the header's height (and the
        // added rows') as its trailing pad.
        let (added, addedHunks) = try Self.layout(old: [], new: ["a", "b", "c"])
        #expect(addedHunks.count == 1)
        #expect(added.new.gaps(beforeLine: 0).map(\.id) == [Layout.headerGapID(0)])
        #expect(added.oldTrailingPad == Self.headerHeight + 3 * Self.lineHeight)
        #expect(added.height(.old) == added.height(.new))
    }

    @Test func trailingPadEvensEOF() throws {
        // Four lines added at the end: the old side pads four rows after its last line.
        let (layout, _) = try Self.layout()
        #expect(layout.oldTrailingPad == 4 * Self.lineHeight)
        #expect(layout.newTrailingPad == 0)
        #expect(layout.height(.old) == layout.height(.new))

        // Two lines removed at the end: the new side pads.
        let (shorter, _) = try Self.layout(new: Array(Self.oldLines.dropLast(2)))
        #expect(shorter.newTrailingPad == 2 * Self.lineHeight)
        #expect(shorter.oldTrailingPad == 0)
        #expect(shorter.height(.old) == shorter.height(.new))
    }

    @Test func gapsAfterTheLastLineAreProjectionGaps() throws {
        // A comment below the new side's last line ("tail 4").
        let last = Self.newLines.count - 1
        let (layout, _) = try Self.layout(comments: [Layout.Comment(id: "eof", side: .new, line: last, height: 50)])
        let id = Layout.commentGapID("eof")

        // Each side has the room after its last line, as a gap before the line past its end.
        #expect(layout.new.gaps(beforeLine: Self.newLines.count).map(\.id) == [id])
        let oldEnd = layout.old.gaps(beforeLine: Self.oldLines.count)
        // The old side pads the four added rows first (hatched like any pad), then the box.
        #expect(oldEnd.map(\.id).last == id)
        #expect(oldEnd.first?.id.hasPrefix("pad-") == true && oldEnd.first?.height == 4 * Self.lineHeight)
        #expect(layout.oldTrailingPad == 4 * Self.lineHeight + 50 && layout.newTrailingPad == 50)
        #expect(layout.height(.old) == layout.height(.new))
    }
}
