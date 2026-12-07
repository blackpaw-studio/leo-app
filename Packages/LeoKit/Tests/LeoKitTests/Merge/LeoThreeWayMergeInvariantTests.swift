import Testing

@testable import LeoKit

/// Seeded random merges checked against invariants any correct diff3 keeps.
/// Mine and theirs are edits of base, with CRLF lines, missing final newlines
/// and some over-cap runs mixed in.
struct LeoThreeWayMergeInvariantTests {
    /// A tiny deterministic generator (LCG), so failures reproduce.
    private struct Generator {
        var state: UInt64
        mutating func next(_ bound: Int) -> Int {
            state = state &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int((state >> 33) % UInt64(bound))
        }
        mutating func chance(_ oneIn: Int) -> Bool { next(oneIn) == 0 }
    }

    /// A version as lines; only the last line may lack a terminator.
    private struct Version: Equatable {
        var lines: [(content: String, terminator: String?)]

        var text: String { lines.map { $0.content + ($0.terminator ?? "") }.joined() }
        var hasFinalNewline: Bool { lines.last?.terminator != nil }

        static func == (lhs: Self, rhs: Self) -> Bool { lhs.text == rhs.text }
    }

    private static let contents = ["a", "b", "c"]
    private static let newContents = ["a", "b", "c", "x", "y"]

    private func base(_ generator: inout Generator) -> Version {
        let count = generator.next(7)
        var version = Version(lines: (0..<count).map { _ in
            (Self.contents[generator.next(3)], generator.chance(3) ? "\r\n" : "\n")
        })
        if count > 0, generator.chance(3) { version.lines[count - 1].terminator = nil }
        return version
    }

    /// The terminator an edit types: base's majority, as the merge renders non-theirs lines.
    private func typed(_ base: Version) -> String {
        let terminators = base.lines.compactMap(\.terminator)
        let crlf = terminators.filter { $0 == "\r\n" }.count
        return crlf > terminators.count - crlf ? "\r\n" : "\n"
    }

    /// Base with up to two inserts, deletes or modifies, and sometimes the final newline toggled.
    private func edit(_ base: Version, _ generator: inout Generator) -> Version {
        var version = base
        let newline = typed(base)
        for _ in 0..<generator.next(3) {
            let count = version.lines.count
            switch generator.next(3) {
            case 0:
                let index = generator.next(count + 1)
                if index == count, count > 0, version.lines[count - 1].terminator == nil {
                    version.lines[count - 1].terminator = newline
                    version.lines.append((Self.newContents[generator.next(5)], nil))
                } else {
                    version.lines.insert((Self.newContents[generator.next(5)], newline), at: index)
                }
            case 1 where count > 0:
                version.lines.remove(at: generator.next(count))
            case 2 where count > 0:
                let index = generator.next(count)
                let terminator = version.lines[index].terminator == nil ? nil : newline
                version.lines[index] = (Self.newContents[generator.next(5)], terminator)
            default:
                break
            }
        }
        if let last = version.lines.indices.last, generator.chance(5) {
            version.lines[last].terminator = version.lines[last].terminator == nil ? newline : nil
        }
        return version
    }

    @Test("chunks tile every side; an untouched side yields the other byte-exactly; an untouched flag keeps base's")
    func randomMergesKeepInvariants() throws {
        var generator = Generator(state: 0x5EED)
        for _ in 0..<3000 {
            let base = base(&generator)
            let mine = edit(base, &generator)
            let theirs = edit(base, &generator)
            let cap = generator.chance(5) ? 1 : LeoLineDiff.defaultMaxEditDistance
            let result = try LeoThreeWayMerge.merge(base: base.text, mine: mine.text, theirs: theirs.text, maxEditDistance: cap)
            let context = Comment(rawValue: "base \(base.text.debugDescription) mine \(mine.text.debugDescription) "
                + "theirs \(theirs.text.debugDescription) cap \(cap)")
            let texts = (base: LeoMergeText(base.text), mine: LeoMergeText(mine.text), theirs: LeoMergeText(theirs.text))
            checkTiling(result, counts: [base.lines.count, mine.lines.count, theirs.lines.count], context)
            checkChunkContents(result, texts, context)

            let choiceSets: [LeoMergeResult.Choice] = [.mine, .theirs, .mineThenTheirs]
            let rendered = choiceSets.map { choice in
                result.text(choosing: Dictionary(uniqueKeysWithValues: result.conflicts.map { ($0, choice) }))
            }
            for (choice, text) in zip(choiceSets, rendered) {
                checkLastLineNewline(result, choice, text, mine: mine, theirs: theirs, context)
            }
            if mine == base { #expect(rendered.allSatisfy { Array($0.utf8) == Array(theirs.text.utf8) }, context) }
            if theirs == base { checkUntouchedTheirs(rendered, mine: mine, base: base, context) }
            if mine.hasFinalNewline == base.hasFinalNewline, theirs.hasFinalNewline == base.hasFinalNewline {
                for text in rendered where !text.isEmpty {
                    #expect((text.utf8.last == UInt8(ascii: "\n")) == base.hasFinalNewline, context)
                }
            }
        }
    }

    /// Untouched theirs gives back mine byte for byte when the file has one line
    /// ending. In a mixed-ending file, endings follow theirs (decision 2) and
    /// lines compare without endings: a mine line can align with a duplicate
    /// base line of the other ending (or, past the cap, with none), and that
    /// line's ending is rendered. Contents and the final newline stay exact.
    private func checkUntouchedTheirs(_ rendered: [String], mine: Version, base: Version, _ context: Comment) {
        guard LeoLineEndings.detect(base.text) == .mixed else {
            #expect(rendered.allSatisfy { Array($0.utf8) == Array(mine.text.utf8) }, context)
            return
        }
        for text in rendered {
            #expect(LeoMergeText(text).contents == LeoMergeText(mine.text).contents, context)
            #expect(LeoMergeText(text).hasFinalNewline == mine.hasFinalNewline, context)
        }
    }

    /// The result's last line ends with a newline exactly when the line that
    /// supplied it does on its own side. A line both sides share (.unchanged,
    /// .both) may take either side's, and must when they agree.
    private func checkLastLineNewline(
        _ result: LeoMergeResult,
        _ choice: LeoMergeResult.Choice,
        _ text: String,
        mine: Version,
        theirs: Version,
        _ context: Comment
    ) {
        func newline(_ version: Version, _ range: Range<Int>) -> Set<Bool>? {
            range.last.map { [version.lines[$0].terminator != nil] }
        }
        let expected = result.chunks.reversed().lazy.compactMap { chunk -> Set<Bool>? in
            let mineLast = newline(mine, chunk.mine)
            let theirsLast = newline(theirs, chunk.theirs)
            switch chunk.kind {
            case .unchanged, .both: return theirsLast.map { $0.union(mineLast ?? []) }
            case .mine: return mineLast
            case .theirs: return theirsLast
            case .conflict:
                switch choice {
                case .mine: return mineLast
                case .theirs: return theirsLast
                case .mineThenTheirs: return theirsLast ?? mineLast
                }
            }
        }.first
        guard let expected else {
            #expect(text.isEmpty, context)
            return
        }
        #expect(expected.contains(text.utf8.last == UInt8(ascii: "\n")), context)
    }

    private func checkTiling(_ result: LeoMergeResult, counts: [Int], _ context: Comment) {
        let sides: [KeyPath<LeoMergeChunk, Range<Int>>] = [\.base, \.mine, \.theirs]
        for (side, count) in zip(sides, counts) {
            let ranges = result.chunks.map { $0[keyPath: side] }
            #expect(ranges.first?.lowerBound ?? 0 == 0, context)
            #expect(ranges.last?.upperBound ?? 0 == count, context)
            #expect(zip(ranges, ranges.dropFirst()).allSatisfy { $0.upperBound == $1.lowerBound }, context)
        }
    }

    private func checkChunkContents(
        _ result: LeoMergeResult,
        _ texts: (base: LeoMergeText, mine: LeoMergeText, theirs: LeoMergeText),
        _ context: Comment
    ) {
        for chunk in result.chunks {
            let base = texts.base.contents[chunk.base]
            let mine = texts.mine.contents[chunk.mine]
            let theirs = texts.theirs.contents[chunk.theirs]
            switch chunk.kind {
            case .unchanged: #expect(base == mine && base == theirs, context)
            case .mine: #expect(base == theirs, context)
            case .theirs: #expect(base == mine, context)
            case .both: #expect(mine == theirs, context)
            case .conflict: #expect(result.isTooLarge || mine != theirs, context)
            }
        }
    }
}
