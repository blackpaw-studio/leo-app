import Foundation
import Testing

@testable import LeoKit

struct LeoRipgrepJSONParserTests {
    static let versions = LeoGitFixtures.versions(tool: "rg")

    static func parseAll(_ data: Data, chunkSize: Int? = nil) throws -> [LeoSearchFileResult] {
        var parser = LeoRipgrepJSONParser()
        var results: [LeoSearchFileResult] = []
        let size = chunkSize ?? max(data.count, 1)
        var offset = 0
        while offset < data.count {
            results += try parser.consume(data.subdata(in: offset..<min(offset + size, data.count)))
            offset += size
        }
        results += try parser.finish()
        return results
    }

    static func byPath(_ results: [LeoSearchFileResult]) -> [String: LeoSearchFileResult] {
        Dictionary(uniqueKeysWithValues: results.map { ($0.path, $0) })
    }

    @Test(arguments: versions)
    func groupsMatchesPerFileAndStripsTheDotSlash(version: String) throws {
        let results = Self.byPath(try Self.parseAll(LeoGitFixtures.data(version, "search.fixed", tool: "rg")))
        let plain = try #require(results["plain.txt"])
        #expect(plain.matches.map(\.line) == [1, 3])
        #expect(plain.matches[0].lineText == "plain match here")
        #expect(plain.matches[0].ranges == [6..<11])
        #expect(plain.matches[1].ranges == [7..<12, 17..<22])
        #expect(results["sub/inner.txt"]?.matches.first?.line == 1)
        #expect(results["sp ace.txt"] != nil)
        #expect(results["café.txt"] != nil)
        #expect(results["binary.dat"] == nil, "rg reports no match records for a binary file")
        #expect(!results.keys.contains { $0.hasPrefix("./") })
    }

    @Test(arguments: versions)
    func multibyteColumnsBecomeUTF16Ranges(version: String) throws {
        let results = Self.byPath(try Self.parseAll(LeoGitFixtures.data(version, "search.fixed", tool: "rg")))
        let match = try #require(results["unicode.txt"]?.matches.first)
        #expect(match.lineText == "héllo wörld 😀 match tail")
        // Bytes 19..<24 in UTF-8; the emoji is two UTF-16 units and four bytes.
        #expect(match.ranges == [15..<20])
        #expect((match.lineText as NSString).substring(with: NSRange(match.ranges[0])) == "match")
    }

    @Test(arguments: versions)
    func aLongLineIsKeptWholeUnderJSON(version: String) throws {
        let results = Self.byPath(try Self.parseAll(LeoGitFixtures.data(version, "search.fixed", tool: "rg")))
        let match = try #require(results["long.txt"]?.matches.first)
        #expect(match.lineText.utf16.count == 467)
        #expect(match.ranges == [451..<456])
    }

    @Test(arguments: versions)
    func chunkSplitMidRecordYieldsSameResults(version: String) throws {
        let data = try LeoGitFixtures.data(version, "search.fixed", tool: "rg")
        let whole = try Self.parseAll(data)
        #expect(try Self.parseAll(data, chunkSize: 7) == whole)
        #expect(try Self.parseAll(data, chunkSize: 1) == whole)
    }

    @Test(arguments: versions)
    func dashPatternFixtureParses(version: String) throws {
        let results = try Self.parseAll(LeoGitFixtures.data(version, "search.dash-pattern", tool: "rg"))
        #expect(results.map(\.path) == ["-dash.txt"])
        #expect(results[0].matches[0].ranges == [12..<17])
    }

    @Test(arguments: versions)
    func noMatchesIsAnEmptyResult(version: String) throws {
        #expect(try Self.parseAll(Data()).isEmpty)
    }

    @Test func nonUTF8PathDecodedFromBytes() throws {
        // `café.txt` in latin-1: 63 61 66 E9 2E 74 78 74. Hand-written: APFS can't capture one.
        let path = "Y2Fm6S50eHQ="
        let line = Data("caf\u{e9} match\n".utf8)  // the line itself is valid UTF-8 here
        let text = """
            {"type":"begin","data":{"path":{"bytes":"\(path)"}}}
            {"type":"match","data":{"path":{"bytes":"\(path)"},"lines":{"bytes":"\(line.base64EncodedString())"},"line_number":4,"absolute_offset":0,"submatches":[{"match":{"text":"match"},"start":6,"end":11}]}}
            {"type":"end","data":{"path":{"bytes":"\(path)"},"binary_offset":null,"stats":{}}}

            """
        let result = try #require(Self.parseAll(Data(text.utf8)).first)
        #expect(result.path == "caf\u{FFFD}.txt")
        #expect(result.pathIsLossy)
        #expect(result.matches[0].lineText == "café match")
        #expect(result.matches[0].ranges == [5..<10])
        #expect(result.matches[0].line == 4)
    }

    @Test func utf8PathsAreNotMarkedLossy() throws {
        let results = try Self.parseAll(LeoGitFixtures.data(Self.versions[0], "search.fixed", tool: "rg"))
        #expect(results.allSatisfy { !$0.pathIsLossy })
    }

    @Test func aFileWithoutAnEndRecordIsFlushedByFinish() throws {
        let text = """
            {"type":"begin","data":{"path":{"text":"./a.txt"}}}
            {"type":"match","data":{"path":{"text":"./a.txt"},"lines":{"text":"x\\n"},"line_number":1,"absolute_offset":0,"submatches":[{"match":{"text":"x"},"start":0,"end":1}]}}

            """
        var parser = LeoRipgrepJSONParser()
        #expect(try parser.consume(Data(text.utf8)).isEmpty)
        #expect(try parser.finish().map(\.path) == ["a.txt"])
    }

    @Test func malformedJSONAndTruncatedTailThrow() {
        var parser = LeoRipgrepJSONParser()
        #expect(throws: LeoGitParseError.self) { try parser.consume(Data("not json\n".utf8)) }
        var truncated = LeoRipgrepJSONParser()
        #expect(throws: Never.self) { _ = try? truncated.consume(Data(#"{"type":"begin","data":{"path""#.utf8)) }
        #expect(throws: LeoGitParseError.self) { try truncated.finish() }
    }
}

struct LeoGitGrepParserTests {
    static let versions = LeoGitFixtures.versions()

    static func parseAll(_ data: Data, query: LeoSearchQuery, chunkSize: Int? = nil) throws -> [LeoSearchFileResult] {
        var parser = LeoGitGrepParser(query: query)
        var results: [LeoSearchFileResult] = []
        let size = chunkSize ?? max(data.count, 1)
        var offset = 0
        while offset < data.count {
            results += try parser.consume(data.subdata(in: offset..<min(offset + size, data.count)))
            offset += size
        }
        results += try parser.finish()
        return results
    }

    static let literal = LeoSearchQuery(pattern: "match")

    @Test(arguments: versions)
    func firstColumnAndRecomputedRanges(version: String) throws {
        let results = try Self.parseAll(LeoGitFixtures.data(version, "grep.grep"), query: Self.literal)
        let byPath = Dictionary(uniqueKeysWithValues: results.map { ($0.path, $0) })
        let text = try #require(byPath["text.txt"]?.matches.first)
        #expect(text.line == 1)
        #expect(text.lineText == "héllo wörld 😀 match and match")
        // git reports only the first column (byte 20); the second match is recomputed.
        #expect(text.ranges == [15..<20, 25..<30])
        let spaced = try #require(byPath["sp ace.txt"]?.matches.first)
        #expect(spaced.ranges == [0..<5])
        #expect(byPath["text.txt"]?.matches.count == 2, "lines 1 and 2 match; line 3 doesn't")
        #expect(byPath["text.txt"]?.matches.map(\.line) == [1, 2])
    }

    @Test(arguments: versions)
    func regexQueriesAreRecomputedWithICU(version: String) throws {
        let query = LeoSearchQuery(pattern: "mat[c]h", isRegex: true)
        let results = try Self.parseAll(LeoGitFixtures.data(version, "grep.grep-regex"), query: query)
        let text = try #require(results.first { $0.path == "text.txt" }?.matches.first)
        #expect(text.ranges == [15..<20, 25..<30])
    }

    @Test(arguments: versions)
    func chunkSplitMidRecordYieldsSameResults(version: String) throws {
        let data = try LeoGitFixtures.data(version, "grep.grep")
        let whole = try Self.parseAll(data, query: Self.literal)
        #expect(try Self.parseAll(data, query: Self.literal, chunkSize: 3) == whole)
        #expect(try Self.parseAll(data, query: Self.literal, chunkSize: 1) == whole)
    }

    @Test func wholeWordAndCaseOptionsApplyToRecomputedRanges() throws {
        let line = "Match matches MATCH match\n"
        // git reports the column of the first match that satisfies the options.
        let sensitiveRecord = Data("f.txt\u{0}7\u{0}21\u{0}\(line)".utf8)
        let sensitive = LeoSearchQuery(pattern: "match", matchCase: true, wholeWord: true)
        let result = try #require(Self.parseAll(sensitiveRecord, query: sensitive).first)
        #expect(result.matches[0].ranges == [20..<25])
        let insensitiveRecord = Data("f.txt\u{0}7\u{0}1\u{0}\(line)".utf8)
        let insensitive = LeoSearchQuery(pattern: "match", wholeWord: true)
        let all = try #require(Self.parseAll(insensitiveRecord, query: insensitive).first)
        #expect(all.matches[0].ranges == [0..<5, 14..<19, 20..<25])
    }

    @Test func aPatternICUCannotCompileFallsBackToTheReportedColumn() throws {
        // POSIX ERE accepts this; ICU rejects the unbalanced bracket class.
        let record = Data("f.txt\u{0}1\u{0}3\u{0}ab[cd\n".utf8)
        let query = LeoSearchQuery(pattern: "[[:alpha:]\\", isRegex: true)
        let result = try #require(Self.parseAll(record, query: query).first)
        #expect(result.matches[0].ranges.count == 1)
        #expect(result.matches[0].ranges[0].lowerBound == 2)
    }

    @Test func aPathContainingANewlineIsReadAcrossToItsNul() throws {
        let record = Data("a\nb.txt\u{0}2\u{0}1\u{0}match here\n".utf8)
        let result = try #require(Self.parseAll(record, query: Self.literal).first)
        #expect(result.path == "a\nb.txt")
        #expect(result.matches[0].line == 2)
    }

    @Test func aTruncatedRecordThrowsFromFinish() {
        var parser = LeoGitGrepParser(query: Self.literal)
        #expect(throws: Never.self) { _ = try? parser.consume(Data("f.txt\u{0}1\u{0}1\u{0}no newline yet".utf8)) }
        #expect(throws: LeoGitParseError.self) { try parser.finish() }
    }

    @Test func nonNumericLineNumberThrows() {
        var parser = LeoGitGrepParser(query: Self.literal)
        #expect(throws: LeoGitParseError.self) { try parser.consume(Data("f.txt\u{0}x\u{0}1\u{0}t\n".utf8)) }
    }

    @Test func nonUTF8NamesAreFlaggedAndKeptApartFromTheirReplacementCharacterTwin() throws {
        var data = Data("v".utf8)
        data.append(0xFF)
        data.append(contentsOf: Data("\u{0}1\u{0}1\u{0}match raw\n".utf8))
        data.append(Data("v\u{FFFD}\u{0}2\u{0}1\u{0}match twin\n".utf8))

        let results = try Self.parseAll(data, query: Self.literal)
        #expect(results.count == 2, "two different files must not merge into one result")
        #expect(results.filter(\.pathIsLossy).count == 1)
        let lossy = try #require(results.first { $0.pathIsLossy })
        #expect(lossy.matches.map(\.lineText) == ["match raw"])
        let twin = try #require(results.first { !$0.pathIsLossy })
        #expect(twin.matches.map(\.lineText) == ["match twin"])
    }
}
