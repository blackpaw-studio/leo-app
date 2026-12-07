import Foundation

/// A line-based diff3 of two edited versions against their common base.
///
/// Lines are compared without their terminators, so a CRLF/LF difference or
/// a missing final newline is never a line change; `LeoMergeResult` decides
/// endings when it renders (they follow `theirs`). Lines split as
/// `LeoLineDiff` does: on LF and CRLF, not on a lone CR.
public enum LeoThreeWayMerge {
    /// Merges `mine` and `theirs` against `base`. A side whose diff from base
    /// passes `maxEditDistance` counts as one whole-file change, so the
    /// result is a single whole-file chunk (a conflict when both sides
    /// changed) flagged `isTooLarge`. Throws `CancellationError` if the task
    /// is cancelled while diffing.
    public static func merge(
        base: String,
        mine: String,
        theirs: String,
        maxEditDistance: Int = LeoLineDiff.defaultMaxEditDistance
    ) throws -> LeoMergeResult {
        let base = LeoMergeText(base)
        let mine = LeoMergeText(mine)
        let theirs = LeoMergeText(theirs)
        let mineDiff = try diff(from: base, to: mine, maxEditDistance: maxEditDistance)
        let theirsDiff = try diff(from: base, to: theirs, maxEditDistance: maxEditDistance)
        let regions = LeoDiff3.regions(baseCount: base.contents.count, mine: mineDiff.hunks, theirs: theirsDiff.hunks)
        return LeoMergeResult(
            chunks: chunks(for: regions, mine: mine, theirs: theirs),
            isTooLarge: mineDiff.isTooLarge || theirsDiff.isTooLarge,
            base: base,
            mine: mine,
            theirs: theirs)
    }

    private static func diff(
        from base: LeoMergeText,
        to side: LeoMergeText,
        maxEditDistance: Int
    ) throws -> (hunks: [LeoDiffHunk], isTooLarge: Bool) {
        if let hunks = try LeoLineDiff.hunkRanges(fromLines: base.contents, toLines: side.contents, maxEditDistance: maxEditDistance) {
            return (hunks, false)
        }
        return ([LeoDiffHunk(oldRange: base.contents.indices, newRange: side.contents.indices)], true)
    }

    private static func chunks(for regions: [LeoDiff3Region], mine: LeoMergeText, theirs: LeoMergeText) -> [LeoMergeChunk] {
        var conflictCount = 0
        return regions.map { region in
            let kind: LeoMergeChunk.Kind
            switch (region.mineChanged, region.theirsChanged) {
            case (false, false): kind = .unchanged
            case (true, false): kind = .mine
            case (false, true): kind = .theirs
            case (true, true) where mine.contents[region.mine] == theirs.contents[region.theirs]:
                kind = .both
            case (true, true):
                kind = .conflict(LeoMergeResult.ConflictID(index: conflictCount))
                conflictCount += 1
            }
            return LeoMergeChunk(kind: kind, base: region.base, mine: region.mine, theirs: region.theirs)
        }
    }
}

/// One merged span, in order. Ranges are 0-based line indices into base, mine
/// and theirs; an empty range is an insertion point on that side.
public struct LeoMergeChunk: Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        /// No side changed these lines.
        case unchanged
        /// Only mine changed them; merged automatically.
        case mine
        /// Only theirs changed them; merged automatically.
        case theirs
        /// Both sides made the identical change; merged automatically.
        case both
        /// Both sides changed them differently; the user picks.
        case conflict(LeoMergeResult.ConflictID)
    }

    public let kind: Kind
    public let base: Range<Int>
    public let mine: Range<Int>
    public let theirs: Range<Int>
}

/// One version's lines, split once for the merge.
struct LeoMergeText: Equatable, Sendable {
    /// Lines without terminators: what the merge compares and emits.
    let contents: [String]
    /// Each line's own terminator ("\n" or "\r\n"); nil on a last line without one.
    let terminators: [String?]
    /// The terminator most lines use (CRLF only when it outnumbers LF), or nil with no line break.
    let majorityTerminator: String?

    var hasFinalNewline: Bool { terminators.last.flatMap { $0 } != nil }

    func isLast(_ index: Int) -> Bool { index == contents.count - 1 }

    init(_ text: String) {
        let lines = LeoLineDiff.lines(of: text)
        let terminators = lines.map(Self.terminator(of:))
        self.terminators = terminators
        contents = zip(lines, terminators).map { line, terminator in terminator == nil ? line : String(line.dropLast()) }
        let present = terminators.compactMap { $0 }
        let crlf = present.filter { $0 == "\r\n" }.count
        majorityTerminator = present.isEmpty ? nil : (crlf > present.count - crlf ? "\r\n" : "\n")
    }

    /// "\r\n" is one Character in Swift, so a CRLF line's last Character is the whole terminator.
    private static func terminator(of line: String) -> String? {
        switch line.last {
        case "\r\n": "\r\n"
        case "\n": "\n"
        default: nil
        }
    }
}
