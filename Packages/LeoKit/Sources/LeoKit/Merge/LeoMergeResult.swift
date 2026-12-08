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
    /// The final-newline flag when the last line is common to both sides: diff3 on
    /// the flag alone, so mine's if mine changed it from base, else theirs'.
    private let commonFinalNewline: Bool

    init(chunks: [LeoMergeChunk], isTooLarge: Bool, base: LeoMergeText, mine: LeoMergeText, theirs: LeoMergeText) {
        self.chunks = chunks
        self.isTooLarge = isTooLarge
        self.mine = mine
        self.theirs = theirs
        terminator = theirs.majorityTerminator ?? mine.majorityTerminator ?? "\n"
        commonFinalNewline = mine.hasFinalNewline != base.hasFinalNewline ? mine.hasFinalNewline : theirs.hasFinalNewline
    }

    /// Every conflict, in file order.
    public var conflicts: [ConflictID] {
        chunks.compactMap { chunk in
            if case .conflict(let id) = chunk.kind { id } else { nil }
        }
    }

    /// The merged text. A conflict missing from `choices` is unresolved and
    /// renders mine's side. Lines taken from theirs keep their own endings;
    /// every other line gets theirs' majority ending. The final newline
    /// follows the side that supplied the last line (theirs for
    /// mine-then-theirs), and only when it is that side's own last line;
    /// a line last on both sides takes whichever side changed the flag from base.
    public func text(choosing choices: [ConflictID: Choice]) -> String {
        let rendered = chunks.flatMap { lines(for: $0, choices: choices) }
        return rendered.enumerated().map { index, line in
            let isLast = index == rendered.count - 1
            return isLast && !line.endsWithNewline ? line.content : line.content + (line.terminator ?? terminator)
        }.joined()
    }

    private struct Line {
        let content: String
        /// Theirs' own ending for a line taken from theirs; nil takes the merge's.
        let terminator: String?
        /// Whether the text ends with a newline when this is its last line.
        let endsWithNewline: Bool
    }

    private func lines(for chunk: LeoMergeChunk, choices: [ConflictID: Choice]) -> [Line] {
        switch chunk.kind {
        case .unchanged, .both:
            return sharedLines(chunk)
        case .theirs:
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

    // A line is followed by a newline unless it is its side's own last line;
    // only then does it take that side's final-newline flag.

    private func theirsLines(_ range: Range<Int>) -> [Line] {
        range.map { index in
            Line(
                content: theirs.contents[index],
                terminator: theirs.terminators[index],
                endsWithNewline: theirs.isLast(index) ? theirs.hasFinalNewline : true)
        }
    }

    private func mineLines(_ range: Range<Int>) -> [Line] {
        range.map { index in
            Line(content: mine.contents[index], terminator: nil, endsWithNewline: mine.isLast(index) ? mine.hasFinalNewline : true)
        }
    }

    /// Lines both sides share, rendered from theirs. The flag is the common
    /// one when the line is last on both sides, else the flag of the side
    /// it is last on (the other side deleted the lines after it there).
    private func sharedLines(_ chunk: LeoMergeChunk) -> [Line] {
        zip(chunk.mine, chunk.theirs).map { mineIndex, theirsIndex in
            let endsWithNewline = switch (mine.isLast(mineIndex), theirs.isLast(theirsIndex)) {
            case (true, true): commonFinalNewline
            case (true, false): mine.hasFinalNewline
            case (false, true): theirs.hasFinalNewline
            case (false, false): true
            }
            return Line(content: theirs.contents[theirsIndex], terminator: theirs.terminators[theirsIndex], endsWithNewline: endsWithNewline)
        }
    }
}
