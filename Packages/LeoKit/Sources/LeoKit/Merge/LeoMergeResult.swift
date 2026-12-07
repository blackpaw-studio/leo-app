import Foundation

/// The outcome of `LeoThreeWayMerge.merge`: ordered chunks and the text for
/// any set of conflict choices.
public struct LeoMergeResult: Equatable, Sendable {
    /// A conflict's position among the result's conflicts (0-based, in file order).
    public struct ConflictID: Hashable, Comparable, Sendable {
        public let index: Int

        public static func < (lhs: Self, rhs: Self) -> Bool { lhs.index < rhs.index }
    }

    public enum Choice: Equatable, Sendable {
        case mine, theirs, mineThenTheirs
    }

    public let chunks: [LeoMergeChunk]
    /// A diff passed the edit-distance cap, so the chunks are one whole-file chunk.
    public let isTooLarge: Bool

    private let mine: LeoMergeText
    private let theirs: LeoMergeText
    /// Theirs' majority ending, then mine's, else LF.
    private let terminator: String
    private let keepsFinalNewline: Bool

    init(chunks: [LeoMergeChunk], isTooLarge: Bool, mine: LeoMergeText, theirs: LeoMergeText) {
        self.chunks = chunks
        self.isTooLarge = isTooLarge
        self.mine = mine
        self.theirs = theirs
        terminator = theirs.majorityTerminator ?? mine.majorityTerminator ?? "\n"
        keepsFinalNewline = mine.hasFinalNewline || theirs.hasFinalNewline
    }

    /// Every conflict, in file order.
    public var conflicts: [ConflictID] {
        chunks.compactMap { chunk in
            if case .conflict(let id) = chunk.kind { id } else { nil }
        }
    }

    /// The merged text. A conflict missing from `choices` is unresolved and
    /// renders mine's side. Lines taken from theirs keep their own endings;
    /// every other line gets theirs' majority ending. The text ends with a
    /// newline when mine or theirs does.
    public func text(choosing choices: [ConflictID: Choice]) -> String {
        let lines = chunks.flatMap { lines(for: $0, choices: choices) }
        return lines.enumerated().map { index, line in
            let isLast = index == lines.count - 1
            return isLast && !keepsFinalNewline ? line.content : line.content + (line.terminator ?? terminator)
        }.joined()
    }

    private struct Line {
        let content: String
        /// Theirs' own ending for a line taken from theirs; nil takes the merge's.
        let terminator: String?
    }

    private func lines(for chunk: LeoMergeChunk, choices: [ConflictID: Choice]) -> [Line] {
        switch chunk.kind {
        case .unchanged, .theirs, .both:
            return theirsLines(chunk.theirs)
        case .mine:
            return mineLines(chunk.mine)
        case .conflict(let id):
            switch choices[id] {
            case .theirs: return theirsLines(chunk.theirs)
            case .mineThenTheirs: return mineLines(chunk.mine) + theirsLines(chunk.theirs)
            case .mine, nil: return mineLines(chunk.mine)
            }
        }
    }

    private func theirsLines(_ range: Range<Int>) -> [Line] {
        range.map { Line(content: theirs.contents[$0], terminator: theirs.terminators[$0]) }
    }

    private func mineLines(_ range: Range<Int>) -> [Line] {
        mine.contents[range].map { Line(content: $0, terminator: nil) }
    }
}
