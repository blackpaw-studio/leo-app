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
    func summaryReportsSearchedFiles(version: String) throws {
        var parser = LeoRipgrepJSONParser()
        #expect(parser.summary == nil)
        _ = try parser.consume(LeoGitFixtures.data(version, "search.fixed", tool: "rg"))
        _ = try parser.finish()
        // rg's `stats.searches` for the fixture tree (binary.dat counts; .git does not).
        #expect(parser.summary == LeoRipgrepSummary(searchedFiles: 8))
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

    /// One match record for `a.txt` whose line is `line` (sent as bytes) with the given byte ranges.
    static func matchRecord(_ line: [UInt8], submatches: [Range<Int>], line number: Int = 1) -> Data {
        let ranges = submatches.map { #"{"match":{"text":"m"},"start":\#($0.lowerBound),"end":\#($0.upperBound)}"# }
        let record = """
            {"type":"match","data":{"path":{"text":"a.txt"},"lines":{"bytes":"\(Data(line).base64EncodedString())"},\
            "line_number":\(number),"absolute_offset":0,"submatches":[\(ranges.joined(separator: ","))]}}

            """
        return Data(record.utf8)
    }

    @Test func manySubmatchesAfterMultibyteAndInvalidBytesGetExactUTF16Offsets() throws {
        // "é" (2 bytes, 1 unit), "😀" (4 bytes, 2 units), a stray 0xFF (1 byte, one U+FFFD), then "ab ab ab".
        let prefix: [UInt8] = Array("é😀".utf8) + [0xFF]
        let line = prefix + Array("ab ab ab\n".utf8)
        let byteRanges = [0, 3, 6].map { (prefix.count + $0)..<(prefix.count + $0 + 2) }
        let result = try #require(Self.parseAll(Self.matchRecord(line, submatches: byteRanges)).first)
        let match = try #require(result.matches.first)
        #expect(match.ranges == [4..<6, 7..<9, 10..<12])
        #expect(match.ranges.allSatisfy { (match.lineText as NSString).substring(with: NSRange($0)) == "ab" })
    }

    @Test(arguments: [
        Array("plain ascii".utf8), Array("héllo wörld 😀 match".utf8), [0xE1, 0x80, 0x41, 0xFF, 0xF0, 0x9F, 0x98],
        [0xC3], Array("😀😀".utf8) + [0x80, 0x80] + Array("é".utf8),
    ])
    func oneOffsetPassAgreesWithDecodingEachPrefix(bytes: [UInt8]) {
        let offsets = Array(-1...(bytes.count + 2))
        let all = LeoSearchText.utf16Offsets(ofBytes: offsets, in: bytes)
        #expect(offsets.map { all[$0] } == offsets.map { LeoSearchText.utf16Offset(ofByte: $0, in: bytes) })
    }

    @Test func aLineKeepsAtMostTheDisplayCapOfRanges() throws {
        let count = LeoRipgrepJSONParser.maxRangesPerLine + 50
        let line = Array(String(repeating: "x", count: count).utf8) + [UInt8(ascii: "\n")]
        let result = try #require(Self.parseAll(Self.matchRecord(line, submatches: (0..<count).map { $0..<$0 + 1 })).first)
        let ranges = try #require(result.matches.first?.ranges)
        #expect(ranges.count == LeoRipgrepJSONParser.maxRangesPerLine)
        #expect(ranges.first == 0..<1)
        #expect(ranges.last == (LeoRipgrepJSONParser.maxRangesPerLine - 1)..<LeoRipgrepJSONParser.maxRangesPerLine)
    }

    @Test func aLinePastTheRangeCapStillCountsEveryMatch() throws {
        let count = LeoRipgrepJSONParser.maxRangesPerLine + 50
        let line = Array(String(repeating: "x", count: count).utf8) + [UInt8(ascii: "\n")]
        let result = try #require(Self.parseAll(Self.matchRecord(line, submatches: (0..<count).map { $0..<$0 + 1 })).first)
        #expect(result.matches.first?.occurrences == count)
        #expect(result.occurrences == count)
    }

    @Test func occurrencesCountEveryMatchOnEveryLine() throws {
        let three = Array("xaxbx\n".utf8)
        let one = Array("x\n".utf8)
        let data = Self.matchRecord(three, submatches: [0..<1, 2..<3, 4..<5]) + Self.matchRecord(one, submatches: [0..<1], line: 2)
        let result = try #require(Self.parseAll(data).first)
        #expect(result.matches.map(\.occurrences) == [3, 1])
        #expect(result.occurrences == 4)
    }

    @Test func aCancelledParseStopsBetweenRecords() async throws {
        var data = Data()
        for _ in 0..<1_000 { data += Self.matchRecord(Array("x\n".utf8), submatches: [0..<1]) }
        let task = Task { () throws -> [LeoSearchFileResult] in
            withUnsafeCurrentTask { $0?.cancel() }
            var parser = LeoRipgrepJSONParser()
            return try parser.consume(data) + parser.finish()
        }
        await #expect(throws: CancellationError.self) { try await task.value }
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

    /// `lines` is `git grep -n --column -z`, `matches` is the same query with `-o`.
    static func parseAll(lines: Data, matches: Data, query: LeoSearchQuery, chunkSize: Int? = nil) throws -> [LeoSearchFileResult] {
        var parser = LeoGitGrepParser()
        for (data, isMatches) in [(lines, false), (matches, true)] {
            let size = chunkSize ?? max(data.count, 1)
            var offset = 0
            while offset < data.count {
                let chunk = data.subdata(in: offset..<min(offset + size, data.count))
                if isMatches { try parser.consumeMatches(chunk) } else { try parser.consumeLines(chunk) }
                offset += size
            }
        }
        return try parser.finish()
    }

    static func parseAll(_ lines: String, _ matches: String, query: LeoSearchQuery) throws -> [LeoSearchFileResult] {
        try parseAll(lines: Data(lines.utf8), matches: Data(matches.utf8), query: query)
    }

    static let literal = LeoSearchQuery(pattern: "match")

    @Test func gitGrepCountsEveryMatchOnALineEvenThoughItKeepsOneRange() throws {
        let nul = "\u{0}"
        let lines = "a.txt\(nul)1\(nul)1\(nul)needle needle needle\na.txt\(nul)2\(nul)1\(nul)needle\n"
        let matches = "a.txt\(nul)1\(nul)1\(nul)needle\na.txt\(nul)1\(nul)8\(nul)needle\na.txt\(nul)1\(nul)15\(nul)needle\na.txt\(nul)2\(nul)1\(nul)needle\n"
        let file = try #require(Self.parseAll(lines, matches, query: LeoSearchQuery(pattern: "needle")).first)
        #expect(file.matches.map(\.occurrences) == [3, 1])
        #expect(file.matches[0].ranges.count == 1)
    }

    @Test func longLinesAreCutAtMaxColumnsAndFarMatchesLoseTheirRange() throws {
        let nul = "\u{0}"
        let far = String(repeating: "a", count: 1_000) + "needle"
        let near = "needle" + String(repeating: "b", count: 1_000)
        let wide = String(repeating: "é", count: 300) + " needle"  // two bytes each: the cut lands mid-character
        let lines = [("far.txt", 1_001, far), ("near.txt", 1, near), ("wide.txt", 602, wide)]
            .map { "\($0.0)\(nul)1\(nul)\($0.1)\(nul)\($0.2)\n" }.joined()
        let matches = [("far.txt", 1_001), ("near.txt", 1), ("wide.txt", 602)]
            .map { "\($0.0)\(nul)1\(nul)\($0.1)\(nul)needle\n" }.joined()
        let results = try Self.parseAll(lines, matches, query: LeoSearchQuery(pattern: "needle"))
        let byPath = Dictionary(uniqueKeysWithValues: results.map { ($0.path, $0.matches[0]) })

        for match in byPath.values {
            #expect(match.lineText.utf8.count <= LeoSearchCommand.maxColumns, "a kept line is at most rg's --max-columns bytes")
        }
        #expect(byPath["near.txt"]?.ranges == [0..<6], "a match inside the kept bytes keeps its range")
        #expect(byPath["far.txt"]?.ranges == [], "a match past the cut is listed without a range")
        #expect(byPath["wide.txt"]?.lineText == String(repeating: "é", count: 200), "the cut never splits a character")
    }

    static func fixture(_ version: String, _ lines: String, _ matches: String, query: LeoSearchQuery) throws -> [LeoSearchFileResult] {
        try parseAll(lines: LeoGitFixtures.data(version, lines), matches: LeoGitFixtures.data(version, matches), query: query)
    }

    @Test(arguments: versions)
    func eachLineGetsOnlyItsFirstMatchVerifiedAgainstTheLineBytes(version: String) throws {
        let results = try Self.fixture(version, "grep.grep", "grep.grep-only", query: Self.literal)
        let byPath = Dictionary(uniqueKeysWithValues: results.map { ($0.path, $0) })
        let text = try #require(byPath["text.txt"]?.matches.first)
        #expect(text.line == 1)
        #expect(text.lineText == "héllo wörld 😀 match and match")
        // git reports a second match on this line at column 44 (its -o columns drift by the
        // earlier matches' end offsets; the real one is byte 30), so only the first is kept.
        #expect(text.ranges == [15..<20])
        let spaced = try #require(byPath["sp ace.txt"]?.matches.first)
        #expect(spaced.ranges == [0..<5])
        #expect(byPath["text.txt"]?.matches.map(\.line) == [1, 2])
    }

    @Test(arguments: versions)
    func regexQueriesTakeTheirRangesFromGitToo(version: String) throws {
        let query = LeoSearchQuery(pattern: "mat[c]h", isRegex: true)
        let results = try Self.fixture(version, "grep.grep-regex", "grep.grep-regex-only", query: query)
        let text = try #require(results.first { $0.path == "text.txt" }?.matches.first)
        #expect(text.ranges == [15..<20])
    }

    @Test(arguments: versions)
    func chunkSplitMidRecordYieldsSameResults(version: String) throws {
        let lines = try LeoGitFixtures.data(version, "grep.grep")
        let matches = try LeoGitFixtures.data(version, "grep.grep-only")
        let whole = try Self.parseAll(lines: lines, matches: matches, query: Self.literal)
        #expect(try Self.parseAll(lines: lines, matches: matches, query: Self.literal, chunkSize: 3) == whole)
        #expect(try Self.parseAll(lines: lines, matches: matches, query: Self.literal, chunkSize: 1) == whole)
    }

    @Test func wholeWordKeepsOnlyTheFirstMatchNotALiteralSearchHit() throws {
        // `git grep -w match` on this line reports the first word at column 1; a literal search
        // for the second printed "match" would land inside "matches" (6..<11), which -w excludes.
        let line = "match matches match\n"
        let results = try Self.parseAll(
            "f.txt\u{0}1\u{0}1\u{0}\(line)", "f.txt\u{0}1\u{0}1\u{0}match\nf.txt\u{0}1\u{0}14\u{0}match\n",
            query: LeoSearchQuery(pattern: "match", wholeWord: true))
        #expect(try #require(results.first).matches[0].ranges == [0..<5])
    }

    @Test func theFirstMatchKeepsItsPrintedCaseAndColumn() throws {
        let line = "Match matches MATCH match\n"
        let one = try #require(Self.parseAll("f.txt\u{0}7\u{0}21\u{0}\(line)", "f.txt\u{0}7\u{0}21\u{0}match\n", query: LeoSearchQuery(pattern: "match", matchCase: true, wholeWord: true)).first)
        #expect(one.matches[0].ranges == [20..<25])
        let insensitive = try #require(Self.parseAll("f.txt\u{0}7\u{0}1\u{0}\(line)", "f.txt\u{0}7\u{0}1\u{0}Match\n", query: LeoSearchQuery(pattern: "match", wholeWord: true)).first)
        #expect(insensitive.matches[0].ranges == [0..<5])
    }

    @Test func aSecondRunThatDisagreesWithTheLineYieldsNoRangeButKeepsTheLine() throws {
        // The -o run says "other" is at column 3, but the line holds "match" there.
        let changed = try #require(Self.parseAll("f.txt\u{0}1\u{0}3\u{0}xxmatch here\n", "f.txt\u{0}1\u{0}3\u{0}other\n", query: Self.literal).first)
        #expect(changed.matches.count == 1)
        #expect(changed.matches[0].lineText == "xxmatch here")
        #expect(changed.matches[0].ranges.isEmpty)
        // A reported match that would run past the end of the line is not a range either.
        let overrun = try #require(Self.parseAll("f.txt\u{0}1\u{0}5\u{0}abcdma\n", "f.txt\u{0}1\u{0}5\u{0}match\n", query: Self.literal).first)
        #expect(overrun.matches[0].ranges.isEmpty)
        // A column of zero or beyond the line is rejected too.
        let wild = try #require(Self.parseAll("f.txt\u{0}1\u{0}99\u{0}match\n", "f.txt\u{0}1\u{0}99\u{0}match\n", query: Self.literal).first)
        #expect(wild.matches[0].ranges.isEmpty)
    }

    @Test func noRegexRunsOverAgentControlledText() throws {
        // git says the match is "a!" at byte 30. An ICU run of `(a+)+!` over this line would
        // report 0..<31 (and, for `(a+)+$`, would backtrack for ever); the range here can only
        // have come from git's own output.
        let line = String(repeating: "a", count: 30) + "!"
        let query = LeoSearchQuery(pattern: "(a+)+!", isRegex: true)
        let result = try #require(Self.parseAll("f.txt\u{0}1\u{0}30\u{0}\(line)\n", "f.txt\u{0}1\u{0}30\u{0}a!\n", query: query).first)
        #expect(result.matches[0].ranges == [29..<31])

        let hostile = LeoSearchQuery(pattern: "(a+)+$", isRegex: true)
        let none = try #require(Self.parseAll("f.txt\u{0}1\u{0}1\u{0}\(line)\n", "", query: hostile).first)
        #expect(none.matches[0].ranges.isEmpty, "no second-run record for the line: nothing to verify, so no range")
    }

    @Test func aPathContainingANewlineIsReadAcrossToItsNul() throws {
        let result = try #require(Self.parseAll("a\nb.txt\u{0}2\u{0}1\u{0}match here\n", "a\nb.txt\u{0}2\u{0}1\u{0}match\n", query: Self.literal).first)
        #expect(result.path == "a\nb.txt")
        #expect(result.matches[0].line == 2)
        #expect(result.matches[0].ranges == [0..<5])
    }

    @Test func aTruncatedRecordThrowsFromFinish() throws {
        var parser = LeoGitGrepParser()
        try parser.consumeLines(Data("f.txt\u{0}1\u{0}1\u{0}no newline yet".utf8))
        #expect(throws: LeoGitParseError.self) { try parser.finish() }
        var matches = LeoGitGrepParser()
        try matches.consumeMatches(Data("f.txt\u{0}1\u{0}1\u{0}mat".utf8))
        #expect(throws: LeoGitParseError.self) { try matches.finish() }
    }

    @Test func nonNumericLineNumberThrows() {
        var parser = LeoGitGrepParser()
        #expect(throws: LeoGitParseError.self) { try parser.consumeLines(Data("f.txt\u{0}x\u{0}1\u{0}t\n".utf8)) }
    }

    @Test func nonUTF8NamesAreFlaggedAndKeptApartFromTheirReplacementCharacterTwin() throws {
        var lines = Data("v".utf8)
        lines.append(0xFF)
        lines.append(contentsOf: Data("\u{0}1\u{0}1\u{0}match raw\n".utf8))
        lines.append(Data("v\u{FFFD}\u{0}2\u{0}1\u{0}match twin\n".utf8))
        var matches = Data("v".utf8)
        matches.append(0xFF)
        matches.append(contentsOf: Data("\u{0}1\u{0}1\u{0}match\n".utf8))
        matches.append(Data("v\u{FFFD}\u{0}2\u{0}1\u{0}match\n".utf8))

        let results = try Self.parseAll(lines: lines, matches: matches, query: Self.literal)
        #expect(results.count == 2, "two different files must not merge into one result")
        #expect(results.filter(\.pathIsLossy).count == 1)
        let lossy = try #require(results.first { $0.pathIsLossy })
        #expect(lossy.matches.map(\.lineText) == ["match raw"])
        let twin = try #require(results.first { !$0.pathIsLossy })
        #expect(twin.matches.map(\.lineText) == ["match twin"])
    }
}
