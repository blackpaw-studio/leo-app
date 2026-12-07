import Foundation

/// One diff3 region: a run of base lines with the matching runs in mine and
/// theirs, and which sides changed it. An unchanged region changed neither.
struct LeoDiff3Region: Equatable {
    let base: Range<Int>
    let mine: Range<Int>
    let theirs: Range<Int>
    let mineChanged: Bool
    let theirsChanged: Bool
}

/// The diff3 walk over two base-relative hunk lists (base → mine, base → theirs).
/// Hunks from both sides that overlap or touch in base form one changed
/// region, so edits on adjacent lines land in the same region, as in diff3.
enum LeoDiff3 {
    static func regions(baseCount: Int, mine: [LeoDiffHunk], theirs: [LeoDiffHunk]) -> [LeoDiff3Region] {
        var mineSide = Side(hunks: mine)
        var theirsSide = Side(hunks: theirs)
        var regions: [LeoDiff3Region] = []
        var basePosition = 0
        while let start = [mineSide.nextStart, theirsSide.nextStart].compactMap({ $0 }).min() {
            if start > basePosition {
                regions.append(unchanged(basePosition..<start, mineSide, theirsSide))
            }
            var end = start
            var mineGroup: [LeoDiffHunk] = []
            var theirsGroup: [LeoDiffHunk] = []
            while true {
                if let hunk = mineSide.take(touching: end) {
                    mineGroup.append(hunk)
                    end = max(end, hunk.oldRange.upperBound)
                } else if let hunk = theirsSide.take(touching: end) {
                    theirsGroup.append(hunk)
                    end = max(end, hunk.oldRange.upperBound)
                } else {
                    break
                }
            }
            let base = start..<end
            regions.append(LeoDiff3Region(
                base: base,
                mine: mineSide.consume(mineGroup, over: base),
                theirs: theirsSide.consume(theirsGroup, over: base),
                mineChanged: !mineGroup.isEmpty,
                theirsChanged: !theirsGroup.isEmpty))
            basePosition = end
        }
        if basePosition < baseCount {
            regions.append(unchanged(basePosition..<baseCount, mineSide, theirsSide))
        }
        return regions
    }

    private static func unchanged(_ base: Range<Int>, _ mine: Side, _ theirs: Side) -> LeoDiff3Region {
        LeoDiff3Region(base: base, mine: mine.shifted(base), theirs: theirs.shifted(base), mineChanged: false, theirsChanged: false)
    }

    /// One side's hunks, consumed in base order, and how far its line
    /// numbers have drifted from base's after the hunks consumed so far.
    private struct Side {
        let hunks: [LeoDiffHunk]
        private var next = 0
        private var delta = 0

        init(hunks: [LeoDiffHunk]) { self.hunks = hunks }

        var nextStart: Int? { next < hunks.count ? hunks[next].oldRange.lowerBound : nil }

        /// The next hunk if it starts at or before `end` (overlapping or touching), consumed.
        mutating func take(touching end: Int) -> LeoDiffHunk? {
            guard next < hunks.count, hunks[next].oldRange.lowerBound <= end else { return nil }
            defer { next += 1 }
            return hunks[next]
        }

        /// The range an unchanged run of base lines has on this side.
        func shifted(_ base: Range<Int>) -> Range<Int> {
            (base.lowerBound + delta)..<(base.upperBound + delta)
        }

        /// This side's range for a changed region: its hunks in the region plus
        /// the unchanged base lines around them. Advances the drift past them.
        mutating func consume(_ group: [LeoDiffHunk], over base: Range<Int>) -> Range<Int> {
            guard let first = group.first, let last = group.last else { return shifted(base) }
            let lower = first.newRange.lowerBound - (first.oldRange.lowerBound - base.lowerBound)
            let upper = last.newRange.upperBound + (base.upperBound - last.oldRange.upperBound)
            delta = last.newRange.upperBound - last.oldRange.upperBound
            return lower..<upper
        }
    }
}
