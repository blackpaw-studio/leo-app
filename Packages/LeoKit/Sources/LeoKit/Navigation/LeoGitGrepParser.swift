import Foundation

/// Parser for the two `git grep` runs behind a search: `-n --column -z` gives each matching
/// line (its text and the column of its first match), and the same query with `-o` gives the
/// text of every match, one record each.
///
/// Positions come from git, and no regular expression is ever run here: re-running the user's
/// pattern over file content would let a pattern like `(a+)+$` burn CPU after git's own
/// timeout has passed. Git's `-o --column` is not trusted past the first match of a line (git
/// derives the later columns by adding up end offsets, so they drift), so the first range
/// starts at the column of the plain run, and each later one is found by a literal byte search
/// for the text git printed, after the end of the previous match. A line without match records
/// keeps one range at its reported column.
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

    private let query: LeoSearchQuery
    private var lineReader = LeoGitGrepRecordReader()
    private var matchReader = LeoGitGrepRecordReader()
    // Keyed by the raw name bytes: two names that decode to the same text are different files.
    private var order: [[UInt8]] = []
    private var linesByPath: [[UInt8]: [PendingLine]] = [:]
    private var matchTexts: [LineKey: [[UInt8]]] = [:]

    public init(query: LeoSearchQuery) {
        self.query = query
    }

    /// Feeds the plain run (`git grep -n --column -z`).
    public mutating func consumeLines(_ chunk: Data) throws {
        for record in try lineReader.consume(chunk) {
            if linesByPath[record.path] == nil { order.append(record.path) }
            linesByPath[record.path, default: []].append(PendingLine(line: record.line, column: record.column, text: record.text))
        }
    }

    /// Feeds the `-o` run: each record's text is one match.
    public mutating func consumeMatches(_ chunk: Data) throws {
        for record in try matchReader.consume(chunk) {
            matchTexts[LineKey(path: record.path, line: record.line), default: []].append(record.text)
        }
    }

    /// A line's matches are only known once both runs are in, so results come from here.
    public mutating func finish() throws -> [LeoSearchFileResult] {
        if lineReader.hasPartialRecord || matchReader.hasPartialRecord {
            throw LeoGitParseError.truncated("git grep output ends mid-record")
        }
        let results = order.map { rawPath in
            let name = LeoGitPathText.decode(rawPath)
            let matches = (linesByPath[rawPath] ?? []).map { match(for: $0, path: rawPath) }
            return LeoSearchFileResult(path: name.text, pathIsLossy: name.isLossy, matches: matches)
        }
        order = []
        linesByPath = [:]
        matchTexts = [:]
        return results
    }

    // MARK: Ranges

    private func match(for pending: PendingLine, path: [UInt8]) -> LeoSearchMatch {
        let text = LeoSearchText.strippingLineEnding(String(decoding: pending.text, as: UTF8.self))
        let printed = matchTexts[LineKey(path: path, line: pending.line)] ?? []
        let ranges = printed.isEmpty ? [fallbackRange(pending, text: text)] : ranges(of: printed, in: pending)
        return LeoSearchMatch(line: pending.line, ranges: ranges, lineText: text)
    }

    private func fallbackRange(_ pending: PendingLine, text: String) -> Range<Int> {
        let start = LeoSearchText.utf16Offset(ofByte: pending.column - 1, in: pending.text)
        let length = query.isRegex ? 1 : max(1, query.pattern.utf16.count)
        return start..<min(start + length, max(text.utf16.count, start + 1))
    }

    /// The first match starts at git's column, the rest where their printed text next occurs.
    private func ranges(of printed: [[UInt8]], in pending: PendingLine) -> [Range<Int>] {
        let bytes = Data(pending.text)
        var ranges: [Range<Int>] = []
        var byteCursor = max(0, min(pending.column - 1, bytes.count))
        var utf16Cursor = LeoSearchText.utf16Offset(ofByte: byteCursor, in: pending.text)
        for (index, matchBytes) in printed.enumerated() where !matchBytes.isEmpty {
            var start = byteCursor
            if index > 0 {
                guard let found = bytes.range(of: Data(matchBytes), in: byteCursor..<bytes.count) else { break }
                start = found.lowerBound
                utf16Cursor += Self.utf16Count(of: bytes[byteCursor..<start])
            }
            let end = min(start + matchBytes.count, bytes.count)
            let width = Self.utf16Count(of: bytes[start..<end])
            ranges.append(utf16Cursor..<utf16Cursor + width)
            utf16Cursor += width
            byteCursor = end
        }
        return ranges
    }

    private static func utf16Count(of bytes: Data.SubSequence) -> Int {
        String(decoding: bytes, as: UTF8.self).utf16.count
    }
}
