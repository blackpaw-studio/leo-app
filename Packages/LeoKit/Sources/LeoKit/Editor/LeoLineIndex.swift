import Foundation

/// A replacement of a UTF-16 range, the unit `LeoLineIndex` applies.
public struct LeoLineEdit: Equatable, Sendable {
    public let range: Range<Int>
    public let replacement: String

    public init(range: Range<Int>, replacement: String) {
        self.range = range
        self.replacement = replacement
    }
}

/// Line starts over UTF-16 offsets, for the gutter, status bar and change
/// bars. A line ends at LF, so CRLF is one terminator (its CR is ordinary
/// content of the line it ends) and a lone CR is not a break. That keeps
/// every edit local: no neighbour character can merge or split a terminator.
/// A trailing newline opens a final empty line, as editors number it.
public struct LeoLineIndex: Equatable, Sendable {
    /// UTF-16 offset of each line's first unit, ascending, starting at 0.
    private let lineStarts: [Int]
    /// Total UTF-16 length of the text.
    public let length: Int

    public init(_ text: String) {
        let units = text.utf16
        self.init(lineStarts: [0] + Self.starts(after: units, base: 0), length: units.count)
    }

    private init(lineStarts: [Int], length: Int) {
        self.lineStarts = lineStarts
        self.length = length
    }

    public var lineCount: Int { lineStarts.count }

    /// The line containing `offset`, clamped to the text. An offset at the
    /// very end of the text belongs to the last line.
    public func line(at offset: Int) -> Int {
        let clamped = min(max(offset, 0), length)
        // Last line start <= clamped.
        var low = 0
        var high = lineStarts.count
        while low < high {
            let mid = (low + high) / 2
            if lineStarts[mid] <= clamped { low = mid + 1 } else { high = mid }
        }
        return low - 1
    }

    /// The line's UTF-16 range including its terminator, or nil for a line
    /// that doesn't exist.
    public func range(ofLine line: Int) -> Range<Int>? {
        guard lineStarts.indices.contains(line) else { return nil }
        let end = line + 1 < lineStarts.count ? lineStarts[line + 1] : length
        return lineStarts[line]..<end
    }

    /// The index after replacing `edit.range` with `edit.replacement`,
    /// rescanning only the replacement. A range outside the text is clamped.
    public func applying(_ edit: LeoLineEdit) -> LeoLineIndex {
        let lower = min(max(edit.range.lowerBound, 0), length)
        let upper = min(max(edit.range.upperBound, lower), length)
        let inserted = edit.replacement.utf16
        let delta = inserted.count - (upper - lower)

        let kept = lineStarts.prefix { $0 <= lower }
        let fresh = Self.starts(after: inserted, base: lower)
        let shifted = lineStarts.drop { $0 <= upper }.map { $0 + delta }
        return LeoLineIndex(lineStarts: Array(kept) + fresh + shifted, length: length + delta)
    }

    /// Start offsets of the lines that begin after each LF in `units`.
    private static func starts(after units: String.UTF16View, base: Int) -> [Int] {
        var result: [Int] = []
        for (offset, unit) in units.enumerated() where unit == 0x0A {
            result.append(base + offset + 1)
        }
        return result
    }
}
