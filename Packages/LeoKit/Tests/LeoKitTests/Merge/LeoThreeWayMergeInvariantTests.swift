import Testing

@testable import LeoKit

/// Seeded random merges checked against invariants any correct diff3 keeps.
struct LeoThreeWayMergeInvariantTests {
    /// A tiny deterministic generator (LCG), so failures reproduce.
    private struct Generator {
        var state: UInt64
        mutating func next(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(bound))
        }
    }

    /// LF text from a small alphabet, so lines repeat and edits collide often.
    private func text(_ generator: inout Generator) -> String {
        let count = generator.next(7)
        return (0..<count).map { _ in ["a", "b", "c"][generator.next(3)] + "\n" }.joined()
    }

    private func lineCount(_ text: String) -> Int { LeoLineDiff.lines(of: text).count }

    @Test("chunks tile every side; an untouched side yields the other exactly; auto-merged chunks keep the other sides' base lines")
    func randomMergesKeepInvariants() throws {
        var generator = Generator(state: 0x5EED)
        for _ in 0..<500 {
            let base = text(&generator), mine = text(&generator), theirs = text(&generator)
            let result = try LeoThreeWayMerge.merge(base: base, mine: mine, theirs: theirs)
            let context = Comment(rawValue: "base \(base.debugDescription) mine \(mine.debugDescription) theirs \(theirs.debugDescription)")
            for (side, count) in [(\LeoMergeChunk.base, lineCount(base)), (\.mine, lineCount(mine)), (\.theirs, lineCount(theirs))] {
                let ranges = result.chunks.map { $0[keyPath: side] }
                #expect(ranges.first?.lowerBound ?? 0 == 0, context)
                #expect(ranges.last?.upperBound ?? 0 == count, context)
                #expect(zip(ranges, ranges.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound }, context)
            }
            let lines = (base: LeoLineDiff.lines(of: base), mine: LeoLineDiff.lines(of: mine), theirs: LeoLineDiff.lines(of: theirs))
            for chunk in result.chunks {
                switch chunk.kind {
                case .unchanged:
                    #expect(lines.base[chunk.base] == lines.mine[chunk.mine] && lines.base[chunk.base] == lines.theirs[chunk.theirs], context)
                case .mine: #expect(lines.base[chunk.base] == lines.theirs[chunk.theirs], context)
                case .theirs: #expect(lines.base[chunk.base] == lines.mine[chunk.mine], context)
                case .both: #expect(lines.mine[chunk.mine] == lines.theirs[chunk.theirs], context)
                case .conflict: #expect(lines.mine[chunk.mine] != lines.theirs[chunk.theirs], context)
                }
            }
            if mine == base { #expect(result.text(choosing: [:]) == theirs, context) }
            if theirs == base { #expect(result.text(choosing: [:]) == mine, context) }
            let allTheirs = Dictionary(uniqueKeysWithValues: result.conflicts.map { ($0, LeoMergeResult.Choice.theirs) })
            if mine == theirs { #expect(result.text(choosing: allTheirs) == theirs, context) }
        }
    }
}
