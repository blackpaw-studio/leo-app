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
///
/// An edit that starts a line and puts whole lines there (its replacement
/// is empty or ends in a line break), like deleting or cutting whole lines,
/// leaves what follows it starting a line: `endLine` keeps its start, on
/// `startLine + insertedBreaks`.
public struct LeoLineShift: Equatable, Sendable {
    let startLine: Int
    let endLine: Int
    let insertedBreaks: Int
    /// The edit starts a line and its replacement is whole lines.
    let replacesWholeLines: Bool
    /// The edit ends exactly at the start of `endLine`.
    let endsAtLineStart: Bool
    /// The edit replaces nothing.
    let isInsertion: Bool

    public init(_ edit: LeoLineEdit, in lines: LeoLineIndex) {
        let lower = min(max(edit.range.lowerBound, 0), lines.length)
        let upper = min(max(edit.range.upperBound, lower), lines.length)
        startLine = lines.line(at: lower)
        endLine = lines.line(at: upper)
        insertedBreaks = edit.replacement.utf16.reduce(0) { $0 + ($1 == Self.lineFeed ? 1 : 0) }
        let isWholeLines = edit.replacement.isEmpty || edit.replacement.utf16.last == Self.lineFeed
        replacesWholeLines = isWholeLines && lines.range(ofLine: startLine)?.lowerBound == lower
        endsAtLineStart = lines.range(ofLine: endLine)?.lowerBound == upper
        isInsertion = lower == upper
    }

    private static let lineFeed: UInt16 = 0x0A

    /// Whether the edit leaves every line's number as it was: it starts and ends in one line and puts no
    /// line break in. Then nothing anchored to a line moves, and no range of lines changes (the property tests
    /// in `LeoFoldModelFastPathTests` check this against the full mapping, edit by edit).
    public var keepsLineNumbers: Bool { startLine == endLine && insertedBreaks == 0 }

    /// The line holding the end of the edit, after it.
    var lastEditedLine: Int { startLine + insertedBreaks }

    var delta: Int { insertedBreaks - (endLine - startLine) }

    /// Whether `line`'s start was inside the replaced text.
    private func lostStart(_ line: Int) -> Bool {
        line > startLine && line <= endLine && !(replacesWholeLines && line == endLine)
    }

    /// Where an element anchored to the start of `line` goes: a line that lost
    /// its start goes to the line its text merged into.
    public func anchor(_ line: Int) -> Int {
        if line <= startLine { return line }
        return lostStart(line) ? lastEditedLine : line + delta
    }

    /// Whether the edit changes the text of `lines` or joins it to a line
    /// outside them. Removing or adding whole lines next to them does
    /// neither; adding them between two of its lines does.
    public func touches(_ lines: Range<Int>) -> Bool {
        if replacesWholeLines && isInsertion { return lines.lowerBound < startLine && startLine < lines.upperBound }
        let keepsEndLine = replacesWholeLines && endsAtLineStart && endLine > startLine
        return lines.overlaps(startLine..<(keepsEndLine ? endLine : endLine + 1))
    }

    /// Whether the edit removes `line` or joins it to the line below: it
    /// lost its own start, or the replaced text includes its line break.
    /// Typing within the line does neither.
    public func joinsOrRemoves(line: Int) -> Bool {
        lostStart(line) || (startLine <= line && line < endLine)
    }

    /// Whether the edit leaves an inline fold with no header to hang from:
    /// it removes or joins its host line `host` (the line above the hidden
    /// lines), or breaks a new line after the host's last character (the
    /// blank line would become the host and draw the fold's marker, and a
    /// fold's header is the line it was made on). A break inside the host
    /// keeps the fold on the split-off tail.
    public func detachesHost(_ host: Int, by edit: LeoLineEdit, in lines: LeoLineIndex) -> Bool {
        if joinsOrRemoves(line: host) { return true }
        guard startLine == host, insertedBreaks > 0, let next = lines.range(ofLine: host + 1) else { return false }
        return edit.range.lowerBound >= next.lowerBound - 1
    }

    /// A range of whole lines after the edit, or nil once nothing is left.
    /// A line the edit merged is outside the range whenever part of it was
    /// outside: an edit never puts text that was outside into the range.
    /// Whole lines an edit puts at the range's first or last line go outside
    /// it too: whatever an edit (an undo, a paste) puts back beside a range
    /// is never hidden, and what stayed in it stays.
    public func range(_ lines: Range<Int>) -> Range<Int>? {
        let lower: Int
        if replacesWhole(lines.lowerBound) {
            lower = lastEditedLine
        } else {
            lower = lostStart(lines.lowerBound) ? lastEditedLine + 1 : anchor(lines.lowerBound)
        }
        let upper: Int
        if replacesWhole(lines.upperBound) {
            upper = startLine
        } else {
            upper = lostStart(lines.upperBound) ? lastEditedLine : anchor(lines.upperBound)
        }
        return lower < upper ? lower..<upper : nil
    }

    /// Whether a whole-lines edit puts its lines at `line`: the text that
    /// was there, if any is left, follows them.
    private func replacesWhole(_ line: Int) -> Bool {
        replacesWholeLines && line >= startLine && line <= endLine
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
