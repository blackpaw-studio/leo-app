import Foundation

/// The line-level difference between a buffer's old text and the text
/// reloaded from disk, in the form `LeoReloadMapping` maps lines through.
public struct LeoReloadDiff: Equatable, Sendable {
    enum Shape: Equatable, Sendable {
        case hunks([LeoDiffHunk])
        /// Past the edit-distance cap: no hunks to map through.
        case tooLarge
    }

    let shape: Shape
    /// Lines in the new text, numbered as the editor does.
    public let newLineCount: Int

    /// Past the edit-distance cap: there are no blocks to show or map through.
    public var isTooLarge: Bool { shape == .tooLarge }

    /// The new-side lines of each changed or inserted block, in order. A
    /// pure deletion is an empty range at its position, which a highlight
    /// skips. Empty when `isTooLarge`.
    public var changedNewLines: [Range<Int>] {
        guard case .hunks(let hunks) = shape else { return [] }
        return hunks.map(\.newRange)
    }

    /// The change bars for the same diff, so a reload runs Myers once.
    public var lineDiff: LeoLineDiffResult {
        guard case .hunks(let hunks) = shape else { return .tooLarge }
        return .changes(hunks.flatMap(LeoLineDiff.change(for:)))
    }

    init(shape: Shape, newLineCount: Int) {
        self.shape = shape
        self.newLineCount = newLineCount
    }

    public init(from old: String, to new: String, maxEditDistance: Int = LeoLineDiff.defaultMaxEditDistance) throws {
        let hunks = try LeoLineDiff.hunkRanges(from: old, to: new, maxEditDistance: maxEditDistance)
        self.init(shape: hunks.map(Shape.hunks) ?? .tooLarge, newLineCount: LeoLineIndex(new).lineCount)
    }
}

/// Maps a line in the text before a reload to the matching line after it.
public enum LeoReloadMapping {
    public static func mapPosition(_ line: Int, through diff: LeoReloadDiff) -> Int {
        let mapped: Int
        switch diff.shape {
        case .tooLarge:
            mapped = line
        case .hunks(let hunks):
            mapped = map(line, through: hunks)
        }
        return min(max(mapped, 0), max(diff.newLineCount - 1, 0))
    }

    /// An unchanged line keeps its place shifted by the hunks above it; a
    /// line inside a changed block goes to the start of its replacement.
    private static func map(_ line: Int, through hunks: [LeoDiffHunk]) -> Int {
        var delta = 0
        for hunk in hunks {
            if line < hunk.oldRange.lowerBound { break }
            if hunk.oldRange.contains(line) { return hunk.newRange.lowerBound }
            delta += hunk.newRange.count - hunk.oldRange.count
        }
        return line + delta
    }
}
