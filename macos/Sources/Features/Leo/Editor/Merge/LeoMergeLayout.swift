import CoreGraphics
import Foundation
import LeoKit

/// Aligns the merge view's three panes (agent's, yours, result) so each
/// chunk starts at the same y in all of them. Pure geometry: it builds
/// `LeoTextProjection` gap spacers and never touches TextKit.
///
/// A pane that shows fewer lines of a chunk than the tallest pane gets a gap
/// below the chunk (above the next chunk's first line, or past the last line
/// for the final chunk, which is what evens the panes' ends).
enum LeoMergeLayout {
    /// One chunk's content lines in each pane (0-based, content lines only).
    struct Extent: Equatable {
        let theirs: Range<Int>
        let mine: Range<Int>
        let result: Range<Int>
    }

    struct Panes: Equatable {
        let agent: LeoTextProjection
        let yours: LeoTextProjection
        let result: LeoTextProjection
    }

    /// The gap id for the padding after chunk `chunk` in a pane.
    static func padID(chunk: Int, pane: String) -> String { "merge-pad-\(chunk)-\(pane)" }

    static func projections(for extents: [Extent], lineHeight: CGFloat) -> Panes {
        let rowCounts = extents.map { max($0.theirs.count, $0.mine.count, $0.result.count) }
        func projection(pane: String, lines: KeyPath<Extent, Range<Int>>) -> LeoTextProjection {
            LeoTextProjection(extents.enumerated().compactMap { index, extent in
                let range = extent[keyPath: lines]
                let missing = rowCounts[index] - range.count
                guard missing > 0 else { return nil }
                return .gap(beforeLine: range.upperBound, height: CGFloat(missing) * lineHeight, id: padID(chunk: index, pane: pane))
            })
        }
        return Panes(
            agent: projection(pane: "agent", lines: \.theirs),
            yours: projection(pane: "yours", lines: \.mine),
            result: projection(pane: "result", lines: \.result))
    }
}
