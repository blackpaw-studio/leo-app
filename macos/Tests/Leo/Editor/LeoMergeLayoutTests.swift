import CoreGraphics
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

struct LeoMergeLayoutTests {
    private let lineHeight: CGFloat = 10

    /// The y of a line's top in a projected pane: its row plus every gap above it.
    private func top(of line: Int, in projection: LeoTextProjection) -> CGFloat {
        CGFloat(projection.displayRow(forLine: line)) * lineHeight
            + projection.gaps.filter { $0.line <= line }.reduce(0) { $0 + $1.height }
    }

    /// The height of a pane's `lineCount` lines plus all its gaps.
    private func height(of projection: LeoTextProjection, lineCount: Int) -> CGFloat {
        CGFloat(lineCount) * lineHeight + projection.gaps.reduce(0) { $0 + $1.height }
    }

    @Test func alignedChunkStartsShareDisplayRow() {
        let extents = [
            LeoMergeLayout.Extent(theirs: 0..<1, mine: 0..<1, result: 0..<1),
            LeoMergeLayout.Extent(theirs: 1..<4, mine: 1..<2, result: 1..<3),
            LeoMergeLayout.Extent(theirs: 4..<5, mine: 2..<3, result: 3..<4),
        ]
        let panes = LeoMergeLayout.projections(for: extents, lineHeight: lineHeight)
        for extent in extents {
            let agentTop = top(of: extent.theirs.lowerBound, in: panes.agent)
            #expect(top(of: extent.mine.lowerBound, in: panes.yours) == agentTop)
            #expect(top(of: extent.result.lowerBound, in: panes.result) == agentTop)
        }
    }

    @Test func emptyChunkInAPaneStillAlignsTheNextChunk() {
        let extents = [
            LeoMergeLayout.Extent(theirs: 0..<2, mine: 0..<0, result: 0..<0),
            LeoMergeLayout.Extent(theirs: 2..<3, mine: 0..<1, result: 0..<1),
        ]
        let panes = LeoMergeLayout.projections(for: extents, lineHeight: lineHeight)
        #expect(top(of: 0, in: panes.yours) == top(of: 2, in: panes.agent))
        #expect(top(of: 0, in: panes.result) == top(of: 2, in: panes.agent))
    }

    @Test func trailingPadEvensEOF() {
        let extents = [LeoMergeLayout.Extent(theirs: 0..<3, mine: 0..<1, result: 0..<2)]
        let panes = LeoMergeLayout.projections(for: extents, lineHeight: lineHeight)
        let agentHeight = height(of: panes.agent, lineCount: 3)
        #expect(height(of: panes.yours, lineCount: 1) == agentHeight)
        #expect(height(of: panes.result, lineCount: 2) == agentHeight)
        #expect(panes.yours.gaps.map(\.line) == [1])
    }

    @Test func equalChunksNeedNoGaps() {
        let extents = [LeoMergeLayout.Extent(theirs: 0..<4, mine: 0..<4, result: 0..<4)]
        let panes = LeoMergeLayout.projections(for: extents, lineHeight: lineHeight)
        #expect(panes.agent.isIdentity && panes.yours.isIdentity && panes.result.isIdentity)
    }
}
