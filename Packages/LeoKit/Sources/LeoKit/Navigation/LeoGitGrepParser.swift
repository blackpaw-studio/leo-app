import Foundation

/// Parser for the two `git grep` runs behind a search: `-n --column -z` gives each matching
/// line (its text and the column of its first match), and the same query with `-o` gives the
/// text of every match, one record each.
///
/// Only what git reports reliably is used, and no regular expression is ever run here:
/// re-running the user's pattern over file content would let `(a+)+$` burn CPU after git's own
/// timeout has passed. Git's `-o --column` drifts after the first match of a line, and a
/// literal search for a later match would lose `-w` and regex constraints (`-w match` finding
/// the one inside "matches"), so a line gets at most one range: its first match, starting at
/// the plain run's column and as long as the first `-o` text for that line, accepted only when
/// those bytes equal the line's content at that column. A line whose second run is missing or
/// disagrees is still listed, with no range. The ripgrep path is exact and unaffected.
public struct LeoGitGrepParser {
    private struct LineKey: Hashable {
        let path: [UInt8]
        let line: Int
    }

    private struct PendingLine {
        let line: Int
        let column: Int
        let text: [UInt8]
    }

    private var lineReader = LeoGitGrepRecordReader()
    private var matchReader = LeoGitGrepRecordReader()
    // Keyed by the raw name bytes: two names that decode to the same text are different files.
    private var order: [[UInt8]] = []
    private var linesByPath: [[UInt8]: [PendingLine]] = [:]
    /// The first `-o` text per line: the only second-run record that is used.
    private var firstMatchText: [LineKey: [UInt8]] = [:]

    /// Lines read from the plain run so far, and the files they are in: what a streamed search
    /// checks against its caps.
    public private(set) var lineCount = 0
    public var fileCount: Int { order.count }

    public init() {}

    /// Feeds the plain run (`git grep -n --column -z`).
    public mutating func consumeLines(_ chunk: Data) throws {
        for record in try lineReader.consume(chunk) {
            if linesByPath[record.path] == nil { order.append(record.path) }
            linesByPath[record.path, default: []].append(PendingLine(line: record.line, column: record.column, text: record.text))
            lineCount += 1
        }
    }

    /// Drops a plain-run record cut off when the run was stopped at a cap, so `finish` works.
    public mutating func discardPartialLine() {
        lineReader.discardPartialRecord()
    }

    /// Feeds the `-o` run: each record's text is one match.
    public mutating func consumeMatches(_ chunk: Data) throws {
        for record in try matchReader.consume(chunk) {
            let key = LineKey(path: record.path, line: record.line)
            if firstMatchText[key] == nil { firstMatchText[key] = record.text }
        }
    }

    /// A line's matches are only known once both runs are in, so results come from here.
    public mutating func finish() throws -> [LeoSearchFileResult] {
        if lineReader.hasPartialRecord || matchReader.hasPartialRecord {
            throw LeoGitParseError.truncated("git grep output ends mid-record")
        }
        let results = pendingResults()
        order = []
        linesByPath = [:]
        firstMatchText = [:]
        lineCount = 0
        return results
    }

    /// The files read so far, in order, with the ranges known so far (none before the `-o` run).
    /// A streamed search uses it to pick the files the `-o` run is limited to.
    public func pendingResults() -> [LeoSearchFileResult] {
        order.map { rawPath in
            let name = LeoGitPathText.decode(rawPath)
            let matches = (linesByPath[rawPath] ?? []).map { match(for: $0, path: rawPath) }
            return LeoSearchFileResult(path: name.text, pathIsLossy: name.isLossy, matches: matches)
        }
    }

    // MARK: Ranges

    private func match(for pending: PendingLine, path: [UInt8]) -> LeoSearchMatch {
        let text = LeoSearchText.strippingLineEnding(String(lossyUTF8: pending.text))
        let verified = firstMatchText[LineKey(path: path, line: pending.line)].flatMap { range(of: $0, in: pending) }
        return LeoSearchMatch(line: pending.line, ranges: verified.map { [$0] } ?? [], lineText: text)
    }

    /// The UTF-16 range of `matchText` at git's column, if the line really holds those bytes there.
    private func range(of matchText: [UInt8], in pending: PendingLine) -> Range<Int>? {
        let start = pending.column - 1
        guard !matchText.isEmpty, start >= 0, start + matchText.count <= pending.text.count,
            pending.text[start..<start + matchText.count].elementsEqual(matchText)
        else { return nil }
        let lower = LeoSearchText.utf16Offset(ofByte: start, in: pending.text)
        return lower..<lower + String(lossyUTF8: matchText).utf16.count
    }
}
