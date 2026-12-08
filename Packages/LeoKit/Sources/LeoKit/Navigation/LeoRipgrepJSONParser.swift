import Foundation

/// Incremental parser for `rg --json`. Feed it chunks as they arrive; each `consume` returns
/// the files that finished in that chunk (their `end` record was seen), and `finish` flushes
/// the rest, so streaming results can be added later without changing the parser.
public struct LeoRipgrepJSONParser {
    private struct Text: Decodable {
        let text: String?
        let bytes: String?

        var raw: [UInt8]? {
            if let text { return Array(text.utf8) }
            return bytes.flatMap { Data(base64Encoded: $0) }.map { Array($0) }
        }

        var isLossy: Bool {
            guard let bytes = raw else { return false }
            return String(bytes: bytes, encoding: .utf8) == nil
        }
    }

    private struct Submatch: Decodable {
        let start: Int
        let end: Int
    }

    private struct Stats: Decodable {
        let searches: Int?
    }

    private struct Payload: Decodable {
        let path: Text?
        let lines: Text?
        let line_number: Int?
        let submatches: [Submatch]?
        let stats: Stats?
    }

    private struct Message: Decodable {
        let type: String
        let data: Payload?
    }

    /// Submatch ranges kept per line, for display only (Replace plans on the real content).
    public static let maxRangesPerLine = 200

    private var buffer: [UInt8] = []
    /// rg's closing `summary` record, once it has been read.
    public private(set) var summary: LeoRipgrepSummary?
    private var path: String?
    private var pathIsLossy = false
    private var matches: [LeoSearchMatch] = []
    private let decoder = JSONDecoder()

    public init() {}

    public mutating func consume(_ chunk: Data) throws -> [LeoSearchFileResult] {
        buffer.append(contentsOf: chunk)
        var finished: [LeoSearchFileResult] = []
        var start = 0  // consumed bytes are dropped once at the end, not per line
        defer { buffer.removeSubrange(..<start) }
        while let newline = buffer[start...].firstIndex(of: UInt8(ascii: "\n")) {
            try Task.checkCancellation()
            let line = Array(buffer[start..<newline])
            start = newline + 1
            if line.isEmpty { continue }
            if let file = try handle(line) { finished.append(file) }
        }
        return finished
    }

    /// Flushes a file that never got its `end` record. Throws if the stream stopped mid-record.
    public mutating func finish() throws -> [LeoSearchFileResult] {
        if !buffer.isEmpty { throw LeoGitParseError.truncated("rg output ends mid-record") }
        guard let file = flushFile() else { return [] }
        return [file]
    }

    private mutating func handle(_ line: [UInt8]) throws -> LeoSearchFileResult? {
        let message: Message
        do { message = try decoder.decode(Message.self, from: Data(line)) } catch {
            throw LeoGitParseError.malformed("rg record is not JSON: \(String(lossyUTF8: line.prefix(60)))")
        }
        switch message.type {
        case "begin":
            let started = flushFile()
            try beginFile(message.data?.path)
            return started
        case "match":
            if path == nil { try beginFile(message.data?.path) }
            try appendMatch(message.data)
            return nil
        case "end":
            return flushFile()
        case "summary":
            if let searches = message.data?.stats?.searches { summary = LeoRipgrepSummary(searchedFiles: searches) }
            return nil
        default:
            return nil  // context
        }
    }

    private mutating func beginFile(_ text: Text?) throws {
        guard let raw = text?.raw else { throw LeoGitParseError.malformed("rg record without a path") }
        var name = String(lossyUTF8: raw)
        if name.hasPrefix("./") { name.removeFirst(2) }
        path = name
        pathIsLossy = text?.isLossy ?? false
        matches = []
    }

    private mutating func appendMatch(_ data: Payload?) throws {
        guard let data, let lines = data.lines?.raw, let number = data.line_number else {
            throw LeoGitParseError.malformed("rg match record without lines")
        }
        // `rg --json` ignores `--max-columns`: a minified line can carry hundreds of thousands.
        let all = data.submatches ?? []
        let kept = all.prefix(Self.maxRangesPerLine).filter { $0.start <= $0.end }
        let offsets = LeoSearchText.utf16Offsets(ofBytes: kept.flatMap { [$0.start, $0.end] }, in: lines)
        let ranges = kept.compactMap { submatch -> Range<Int>? in
            guard let lower = offsets[submatch.start], let upper = offsets[submatch.end] else { return nil }
            return lower..<upper
        }
        let text = LeoSearchText.strippingLineEnding(String(lossyUTF8: lines))
        matches.append(LeoSearchMatch(line: number, ranges: ranges, lineText: text, occurrences: all.count))
    }

    private mutating func flushFile() -> LeoSearchFileResult? {
        defer {
            path = nil
            matches = []
        }
        guard let path, !matches.isEmpty else { return nil }
        return LeoSearchFileResult(path: path, pathIsLossy: pathIsLossy, matches: matches)
    }
}

/// What rg's closing `summary` record says about the whole search.
public struct LeoRipgrepSummary: Sendable, Equatable {
    /// Files rg searched (`stats.searches`), for "Searched N files".
    public let searchedFiles: Int

    public init(searchedFiles: Int) {
        self.searchedFiles = searchedFiles
    }
}
