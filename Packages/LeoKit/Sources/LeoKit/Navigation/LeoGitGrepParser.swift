import Foundation

/// Incremental parser for `git grep -n --column -z`: records of `path NUL line NUL column NUL text LF`.
///
/// git reports only the first match's column per line, so the other ranges are recomputed on
/// the line text, with a literal search for `-F` queries and `NSRegularExpression` otherwise.
/// ICU and git's regex dialect can disagree. If recomputing fails or doesn't start at the column
/// git reported, the result falls back to one range at that column (so highlighting may be
/// short, but replace is unaffected: the replace planner decides what changes).
public struct LeoGitGrepParser {
    private let query: LeoSearchQuery
    private let expression: NSRegularExpression?
    private var buffer: [UInt8] = []
    // Keyed by the raw name bytes: two names that decode to the same text are different files.
    private var order: [[UInt8]] = []
    private var matchesByPath: [[UInt8]: [LeoSearchMatch]] = [:]

    public init(query: LeoSearchQuery) {
        self.query = query
        self.expression = query.isRegex ? Self.compile(query) : nil
    }

    /// Records complete as they arrive, but a file's matches are only final at the end of the
    /// stream, so results are returned from `finish`.
    public mutating func consume(_ chunk: Data) throws -> [LeoSearchFileResult] {
        buffer.append(contentsOf: chunk)
        var start = 0  // consumed bytes are dropped once at the end, not per record
        defer { buffer.removeSubrange(..<start) }
        while let record = try nextRecord(from: &start) { add(record) }
        return []
    }

    public mutating func finish() throws -> [LeoSearchFileResult] {
        if !buffer.isEmpty { throw LeoGitParseError.truncated("git grep output ends mid-record") }
        let results = order.map { rawPath in
            let name = LeoGitPathText.decode(rawPath)
            return LeoSearchFileResult(path: name.text, pathIsLossy: name.isLossy, matches: matchesByPath[rawPath] ?? [])
        }
        order = []
        matchesByPath = [:]
        return results
    }

    // MARK: Records

    private struct Record {
        let path: [UInt8]
        let line: Int
        let column: Int
        let text: [UInt8]
    }

    private func nextRecord(from start: inout Int) throws -> Record? {
        var nuls: [Int] = []
        var index = start
        while index < buffer.count, nuls.count < 3 {
            if buffer[index] == 0 { nuls.append(index) }
            index += 1
        }
        guard nuls.count == 3, let end = buffer[(nuls[2] + 1)...].firstIndex(of: UInt8(ascii: "\n")) else { return nil }
        let path = Array(buffer[start..<nuls[0]])
        guard let line = Int(String(decoding: buffer[(nuls[0] + 1)..<nuls[1]], as: UTF8.self)),
            let column = Int(String(decoding: buffer[(nuls[1] + 1)..<nuls[2]], as: UTF8.self))
        else { throw LeoGitParseError.malformed("git grep line or column is not a number") }
        let text = Array(buffer[(nuls[2] + 1)..<end])
        start = end + 1
        return Record(path: path, line: line, column: column, text: text)
    }

    private mutating func add(_ record: Record) {
        let text = LeoSearchText.strippingLineEnding(String(decoding: record.text, as: UTF8.self))
        let reported = LeoSearchText.utf16Offset(ofByte: record.column - 1, in: record.text)
        var ranges = recompute(in: text)
        if ranges.first?.lowerBound != reported {
            ranges = [reported..<min(reported + max(1, fallbackLength), text.utf16.count)]
        }
        if matchesByPath[record.path] == nil { order.append(record.path) }
        matchesByPath[record.path, default: []].append(LeoSearchMatch(line: record.line, ranges: ranges, lineText: text))
    }

    private var fallbackLength: Int { query.isRegex ? 1 : query.pattern.utf16.count }

    // MARK: Recomputing ranges

    private static func compile(_ query: LeoSearchQuery) -> NSRegularExpression? {
        let pattern = query.wholeWord ? "\\b(?:\(query.pattern))\\b" : query.pattern
        return try? NSRegularExpression(pattern: pattern, options: query.matchCase ? [] : [.caseInsensitive])
    }

    private func recompute(in text: String) -> [Range<Int>] {
        let nsText = text as NSString
        let full = NSRange(location: 0, length: nsText.length)
        if query.isRegex {
            guard let expression else { return [] }
            return expression.matches(in: text, range: full).filter { $0.range.length > 0 }.map { $0.range.lowerBound..<$0.range.upperBound }
        }
        guard !query.pattern.isEmpty else { return [] }
        var ranges: [Range<Int>] = []
        var cursor = 0
        let options: NSString.CompareOptions = query.matchCase ? [.literal] : [.literal, .caseInsensitive]
        while cursor < nsText.length {
            let found = nsText.range(of: query.pattern, options: options, range: NSRange(location: cursor, length: nsText.length - cursor))
            if found.location == NSNotFound { break }
            if !query.wholeWord || isWholeWord(found, in: nsText) { ranges.append(found.lowerBound..<found.upperBound) }
            cursor = found.location + max(found.length, 1)
        }
        return ranges
    }

    private func isWholeWord(_ range: NSRange, in text: NSString) -> Bool {
        func isWordCharacter(at index: Int) -> Bool {
            guard index >= 0, index < text.length, let scalar = Unicode.Scalar(text.character(at: index)) else { return false }
            return scalar == "_" || CharacterSet.alphanumerics.contains(scalar)
        }
        return !isWordCharacter(at: range.location - 1) && !isWordCharacter(at: range.location + range.length)
    }
}
