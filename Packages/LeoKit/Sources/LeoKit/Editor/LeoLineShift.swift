import Foundation

/// What a text edit does to line numbers: the lines that keep their number,
/// the lines whose start the edit removed, and the shift of everything after.
///
/// A line's start is the position just after the line break that ends the
/// line before it. It survives an edit unless that line break is inside the
/// replaced range. So for an edit from somewhere in line `startLine` to
/// somewhere in line `endLine` (old numbering), whose replacement holds
/// `insertedBreaks` line breaks:
/// - lines up to `startLine` keep their number (typing at the very start of
///   a line keeps it where it was);
/// - lines `startLine + 1 ... endLine` lose their start: their remaining
///   text now ends the edit, on line `startLine + insertedBreaks`;
/// - later lines move by `insertedBreaks - (endLine - startLine)`.
struct LeoLineShift: Equatable, Sendable {
    let startLine: Int
    let endLine: Int
    let insertedBreaks: Int

    init(_ edit: LeoLineEdit, in lines: LeoLineIndex) {
        let lower = min(max(edit.range.lowerBound, 0), lines.length)
        let upper = min(max(edit.range.upperBound, lower), lines.length)
        startLine = lines.line(at: lower)
        endLine = lines.line(at: upper)
        insertedBreaks = edit.replacement.utf16.reduce(0) { $0 + ($1 == 0x0A ? 1 : 0) }
    }

    /// The line holding the end of the edit, after it.
    var lastEditedLine: Int { startLine + insertedBreaks }

    var delta: Int { insertedBreaks - (endLine - startLine) }

    /// Whether `line`'s start was inside the replaced text.
    private func lostStart(_ line: Int) -> Bool {
        line > startLine && line <= endLine
    }

    /// Where an element anchored to the start of `line` goes: a line that lost
    /// its start goes to the line its text merged into.
    func anchor(_ line: Int) -> Int {
        if line <= startLine { return line }
        return lostStart(line) ? lastEditedLine : line + delta
    }

    /// A range of whole lines after the edit, or nil once nothing is left.
    /// A line the edit merged is outside the range whenever part of it was
    /// outside: an edit never puts text that was outside into the range.
    func range(_ lines: Range<Int>) -> Range<Int>? {
        let lower = lostStart(lines.lowerBound) ? lastEditedLine + 1 : anchor(lines.lowerBound)
        let upper = lostStart(lines.upperBound) ? lastEditedLine : anchor(lines.upperBound)
        return lower < upper ? lower..<upper : nil
    }
}

/// Sorted, disjoint line ranges merged where they overlap or touch.
func leoCoalesced(_ ranges: [Range<Int>]) -> [Range<Int>] {
    ranges.filter { !$0.isEmpty }.sorted { $0.lowerBound < $1.lowerBound }.reduce(into: []) { result, range in
        if let last = result.last, range.lowerBound <= last.upperBound {
            result[result.count - 1] = last.lowerBound..<max(last.upperBound, range.upperBound)
        } else {
            result.append(range)
        }
    }
}
