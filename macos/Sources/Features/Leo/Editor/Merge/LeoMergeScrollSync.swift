import AppKit
import LeoKit

/// The merge view's three panes (agent's, yours, the Result) scroll as one:
/// `LeoDiffScrollSync` over three sides, paired by the merge's chunks. A
/// chunk starts on the same row in every pane (`LeoMergeLayout`), so a
/// chunk's k-th line in one pane sits beside its k-th line in another.
enum LeoMergeScrollSync {
    /// Pane order: agent's (0), yours (1), the Result (2).
    @MainActor
    static func make(
        agent: LeoDiffSide, yours: LeoDiffSide, result: LeoDiffSide,
        extents: @escaping @MainActor () -> [LeoMergeLayout.Extent], didScroll: @escaping @MainActor () -> Void
    ) -> LeoDiffScrollSync {
        LeoDiffScrollSync(sides: [agent, yours, result], referencePair: { source, target, visible in
            referencePair(in: extents(), from: source, to: target, visible: visible)
        }, didScroll: didScroll)
    }

    /// The first line on screen in pane `source` that pane `target` shows a
    /// line beside, and that line.
    static func referencePair(
        in extents: [LeoMergeLayout.Extent], from source: Int, to target: Int, visible: ClosedRange<Int>
    ) -> (source: Int, target: Int)? {
        for extent in extents {
            let from = lines(of: extent, pane: source)
            guard from.upperBound > visible.lowerBound else { continue }
            guard from.lowerBound <= visible.upperBound else { return nil }
            let line = max(from.lowerBound, visible.lowerBound)
            let row = line - from.lowerBound
            let to = lines(of: extent, pane: target)
            if row < to.count { return (line, to.lowerBound + row) }
        }
        return nil
    }

    private static func lines(of extent: LeoMergeLayout.Extent, pane: Int) -> Range<Int> {
        switch pane {
        case 0: extent.theirs
        case 1: extent.mine
        default: extent.result
        }
    }
}
