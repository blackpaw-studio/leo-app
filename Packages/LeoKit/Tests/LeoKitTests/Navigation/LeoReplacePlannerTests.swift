import Foundation
import Testing

@testable import LeoKit

struct LeoReplacePlannerTests {
    static func query(
        _ pattern: String, regex: Bool = false, matchCase: Bool = true, wholeWord: Bool = false
    ) -> LeoSearchQuery {
        LeoSearchQuery(pattern: pattern, isRegex: regex, matchCase: matchCase, wholeWord: wholeWord)
    }

    static func edits(
        _ text: String, _ query: LeoSearchQuery, _ replacement: String, preserveCase: Bool = false
    ) throws -> [LeoReplaceEdit] {
        try LeoReplacePlanner.plan(text: text, query: query, replacement: replacement, preserveCase: preserveCase).get()
    }

    /// Plans and applies, returning the new text.
    static func replaced(
        _ text: String, _ query: LeoSearchQuery, _ replacement: String, preserveCase: Bool = false
    ) throws -> String {
        try #require(LeoReplacePlanner.apply(try edits(text, query, replacement, preserveCase: preserveCase), to: text))
    }

    /// Edits are sorted, inside the text, and never overlap; two insertions never share a spot.
    static func expectWellFormed(_ edits: [LeoReplaceEdit], in text: String) {
        let length = text.utf16.count
        var previousEnd = 0
        var previousWasInsertionAt: Int?
        for edit in edits {
            #expect(edit.range.lowerBound >= previousEnd, "edit \(edit.range) overlaps the one before it")
            #expect(edit.range.upperBound <= length)
            if edit.range.isEmpty {
                #expect(previousWasInsertionAt != edit.range.lowerBound, "two insertions at \(edit.range)")
                previousWasInsertionAt = edit.range.lowerBound
            }
            previousEnd = edit.range.upperBound
        }
    }

    // MARK: Regex replacement templates

    @Test func regexCapturesDollar0To9() throws {
        let text = "abcdefghij"
        let pattern = "(a)(b)(c)(d)(e)(f)(g)(h)(i)(j)"
        let all = try Self.replaced(text, Self.query(pattern, regex: true), "$9$8$7$6$5$4$3$2$1|$0")
        #expect(all == "ihgfedcba|abcdefghij")
        // One digit per reference: `$10` is group 1 then "0", as the spec limits references to $0–$9.
        #expect(try Self.replaced(text, Self.query(pattern, regex: true), "$10") == "a0")
        // A group that exists but didn't take part is empty; one that doesn't exist stays literal.
        #expect(try Self.replaced("x", Self.query("(y)?x", regex: true), "[$1]") == "[]")
        #expect(try Self.replaced("x", Self.query("(x)", regex: true), "$2$1") == "$2x")
        // Every match in the text expands against its own groups.
        #expect(try Self.replaced("k1=v1, k2=v2", Self.query(#"(\w+)=(\w+)"#, regex: true), "$2:$1") == "v1:k1, v2:k2")
    }

    /// Escapes follow VS Code: `\\`, `\$`, `\n`, `\t` and `$$` are special; anything else is as typed.
    @Test(arguments: [
        (#"C:\temp\new"#, "C:\temp\new"), // `\t` is a tab and `\n` a newline: "C:⇥emp⏎ew"
        (#"C:\Users\x"#, #"C:\Users\x"#), // any other `\x` keeps its backslash
        (#"a\\b"#, #"a\b"#), // `\\` is one backslash
        (#"\\n"#, #"\n"#), // …so `\\n` is a backslash then "n"
        (#"\$1"#, "$1"), // `\$` is a literal dollar
        ("$$1", "$1"), // so is `$$`
        ("$$$1", "$x"),
        ("a\\tb", "a\tb"),
        (#"end\"#, #"end\"#), // a trailing backslash stays
        ("$ $a $", "$ $a $"), // a `$` before anything but a digit or `$` stays
        (#"$\$1"#, "$$1"),
    ])
    func regexReplacementEscapesFollowVSCode(template: String, expected: String) throws {
        #expect(try Self.replaced("x", Self.query("(x)", regex: true), template) == expected)
    }

    @Test func literalReplacementIgnoresEscapes() throws {
        #expect(try Self.replaced("x", Self.query("x"), #"C:\temp\new $$1 \$1"#) == #"C:\temp\new $$1 \$1"#)
    }

    // MARK: Cancelling

    @Test func catastrophicPatternStopsWhenAsked() throws {
        // `(a+)+$` backtracks exponentially on a run of "a"s that ends in "b"; without a way to stop,
        // ICU would spend effectively forever inside this one match.
        let text = String(repeating: "a", count: 40) + "b"
        let calls = CallCounter(stopAfter: 50)
        let result = LeoReplacePlanner.plan(
            text: text, query: Self.query("(a+)+$", regex: true), replacement: "x", preserveCase: false,
            shouldStop: calls.shouldStop)
        #expect(result == .failure(.cancelled))
        // Stopped promptly: ICU called back only a few times after being told to stop.
        #expect(calls.count <= 50 + 2)
    }

    @Test func stopIsCheckedBetweenLines() throws {
        let text = Array(repeating: "x", count: 100).joined(separator: "\n")
        let calls = CallCounter(stopAfter: 3)
        let result = LeoReplacePlanner.plan(
            text: text, query: Self.query("x"), replacement: "y", preserveCase: false, shouldStop: calls.shouldStop)
        #expect(result == .failure(.cancelled))
        #expect(calls.count < 100)
        // Never asked to stop, the same plan completes.
        #expect(try Self.edits(text, Self.query("x"), "y").count == 100)
    }

    // MARK: Literal mode

    @Test func literalModeEscapesMetacharactersInPatternAndReplacement() throws {
        let metas = #"a.b*c+d?(e)[f]{2}^$|\g/h"#
        let text = "keep \(metas) keep aXb"
        // Every regex metacharacter in the pattern matches itself, and `.` doesn't match "X".
        let edits = try Self.edits(text, Self.query(metas), "R")
        #expect(edits == [LeoReplaceEdit(range: 5..<(5 + metas.utf16.count), replacement: "R")])
        // `$0`, `$1`, `\` and `$` in the replacement are written as typed.
        let replacement = #"$0 $1 \1 \\ ${x} $"#
        #expect(try Self.replaced("a.b", Self.query("a.b"), replacement) == replacement)
        #expect(try Self.replaced("aXb", Self.query("a.b"), replacement) == "aXb")
    }

    // MARK: Whole word and case

    @Test func wholeWordAndCaseInsensitive() throws {
        let text = "Foo foo FOO food afoo foo_bar foo-bar"
        let insensitiveWords = try Self.replaced(text, Self.query("foo", matchCase: false, wholeWord: true), "X")
        #expect(insensitiveWords == "X X X food afoo foo_bar X-bar")
        #expect(try Self.replaced(text, Self.query("foo", matchCase: true, wholeWord: true), "X")
            == "Foo X FOO food afoo foo_bar X-bar")
        #expect(try Self.replaced(text, Self.query("foo", matchCase: false), "X") == "X X X Xd aX X_bar X-bar")
        // Whole word follows rg's half boundaries: a pattern that starts or ends with a non-word
        // character still matches next to spaces (plain `\b` would miss these).
        #expect(try Self.replaced("a -x- b", Self.query("-x-", wholeWord: true), "Y") == "a Y b")
        // An alternation is wrapped as one unit, so the boundary applies to every branch.
        #expect(try Self.replaced("cat cats dog dogs", Self.query("cat|dog", regex: true, wholeWord: true), "pet")
            == "pet cats pet dogs")
        // Case-insensitive works past ASCII.
        #expect(try Self.replaced("Été ÉTÉ été", Self.query("été", matchCase: false), "x") == "x x x")
    }

    // MARK: Preserve case

    @Test func preserveCaseLowerUpperCapitalized() throws {
        let query = Self.query("foo", matchCase: false)
        let result = try Self.replaced("foo FOO Foo", query, "barBaz", preserveCase: true)
        // all-lower → lowercased; ALL-UPPER → uppercased; Capitalized → first letter
        // title-cased, the rest as typed.
        #expect(result == "barbaz BARBAZ BarBaz")
        // A single capital letter counts as Capitalized, not UPPER.
        #expect(try Self.replaced("A a", Self.query("a", matchCase: false), "xy", preserveCase: true) == "Xy xy")
        // Off means as typed.
        #expect(try Self.replaced("FOO", query, "barBaz", preserveCase: false) == "barBaz")
    }

    @Test func preserveCaseLeavesMixedAndUncasedMatchesAsTyped() throws {
        let query = Self.query("foobar", matchCase: false)
        #expect(try Self.replaced("fooBar FooBar fOOBAR", query, "newName", preserveCase: true)
            == "newName newName newName")
        // Letters are classified ignoring digits and punctuation: "FOO_1" is UPPER, "1_2" has no case.
        #expect(try Self.replaced("FOO_1", Self.query("foo_1", matchCase: false), "a_b", preserveCase: true) == "A_B")
        #expect(try Self.replaced("1_2", Self.query("1_2"), "a_B", preserveCase: true) == "a_B")
    }

    @Test func preserveCaseOnNonASCIIUsesUnicodeMappings() throws {
        let query = Self.query("été", matchCase: false)
        #expect(try Self.replaced("été ÉTÉ Été", query, "hiver", preserveCase: true) == "hiver HIVER Hiver")
        // Full Unicode mappings, locale-independent: ß upper-cases to SS, title-cases to Ss,
        // and the digraph ǆ title-cases to ǅ rather than Ǆ.
        #expect(try Self.replaced("ÉTÉ", query, "maße", preserveCase: true) == "MASSE")
        #expect(try Self.replaced("Été", query, "ßa", preserveCase: true) == "Ssa")
        #expect(try Self.replaced("Été", query, "ǆa", preserveCase: true) == "ǅa")
        #expect(try Self.replaced("ÉTÉ", query, "ǆa", preserveCase: true) == "ǄA")
        // A dotted capital İ lower-cases without a Turkish locale: i + combining dot.
        #expect(try Self.replaced("été", query, "İ", preserveCase: true) == "i\u{307}")
    }

    // MARK: Ranges

    @Test func adjacentAndOverlappingCandidatesAreNonOverlapping() throws {
        // "aa" in "aaaaa" could start at 0, 1, 2 or 3; leftmost-first non-overlapping takes 0 and 2.
        let literal = try Self.edits("aaaaa", Self.query("aa"), "b")
        #expect(literal.map(\.range) == [0..<2, 2..<4])
        #expect(LeoReplacePlanner.apply(literal, to: "aaaaa") == "bba")
        #expect(try Self.edits("abab", Self.query("ab"), "x").map(\.range) == [0..<2, 2..<4])
        #expect(try Self.replaced("aba", Self.query("(a|ab)(c|bcd)?", regex: true), "<$0>") == "<a>b<a>")

        let samples: [(String, LeoSearchQuery)] = [
            ("aaaaa", Self.query("aa")),
            ("xaxbx", Self.query("x*", regex: true)),
            ("ab\nab\r\nab", Self.query("^|$", regex: true)),
            ("one two  three", Self.query(#"\s*"#, regex: true)),
            ("aXa aXXa", Self.query("a.*?a", regex: true)),
        ]
        for (text, query) in samples {
            Self.expectWellFormed(try Self.edits(text, query, "_"), in: text)
        }
        // Empty matches insert (as rg reports them); `^` prefixes every line, and a final line
        // ending doesn't start another line.
        #expect(try Self.replaced("a\nb\r\nc", Self.query("^", regex: true), "// ") == "// a\n// b\r\n// c")
        #expect(try Self.replaced("a\n", Self.query("^", regex: true), "// ") == "// a\n")
        #expect(try Self.edits("", Self.query("^", regex: true), "x").isEmpty)
        // As in rg, an empty match right after a match is skipped: `.*` replaces a line once.
        #expect(try Self.replaced("ab", Self.query(".*", regex: true), "Z") == "Z")
        #expect(try Self.replaced("xaxbx", Self.query("x*", regex: true), "_") == "_a_b_")
    }

    @Test func applyRejectsEditsThatDoNotFitTheText() {
        let text = "a🧵b"
        #expect(LeoReplacePlanner.apply([LeoReplaceEdit(range: 0..<5, replacement: "x")], to: text) == nil)
        #expect(LeoReplacePlanner.apply(
            [LeoReplaceEdit(range: 0..<2, replacement: "x"), LeoReplaceEdit(range: 1..<3, replacement: "y")],
            to: text) == nil)
        #expect(LeoReplacePlanner.apply(
            [LeoReplaceEdit(range: 3..<4, replacement: "x"), LeoReplaceEdit(range: 0..<1, replacement: "y")],
            to: text) == nil)
        // An edge inside a surrogate pair would write half a character.
        #expect(LeoReplacePlanner.apply([LeoReplaceEdit(range: 2..<4, replacement: "x")], to: text) == nil)
        #expect(LeoReplacePlanner.apply([LeoReplaceEdit(range: 1..<3, replacement: "x")], to: text) == "axb")
        #expect(LeoReplacePlanner.apply([], to: text) == text)
    }

    @Test func icuCompileFailureDisablesReplace() throws {
        // Rust-style named groups are valid for rg but not ICU.
        let rustOnly = Self.query(#"(?P<word>\w+)"#, regex: true)
        #expect(!LeoReplacePlanner.canReplace(rustOnly))
        let result = LeoReplacePlanner.plan(text: "abc", query: rustOnly, replacement: "x", preserveCase: false)
        guard case .failure(.patternDoesNotCompile) = result else {
            Issue.record("expected patternDoesNotCompile, got \(result)")
            return
        }
        #expect(!LeoReplacePlanner.canReplace(Self.query("(unclosed", regex: true)))
        // The same text is fine as a literal, and a valid regex can replace.
        #expect(LeoReplacePlanner.canReplace(Self.query("(unclosed")))
        #expect(LeoReplacePlanner.canReplace(Self.query(#"(\w+)"#, regex: true)))
    }

    @Test func utf16RangesOnMultibyteText() throws {
        // 😀 is 2 UTF-16 units, é/日/本 are 1 each, so "needle" starts at 2 + 1 + 4 + 1 + 2 + 1 = 11.
        let text = "😀 café 日本 needle 🧵needle"
        let edits = try Self.edits(text, Self.query("needle"), "pin")
        #expect(edits.map(\.range) == [11..<17, 20..<26])
        #expect(LeoReplacePlanner.apply(edits, to: text) == "😀 café 日本 pin 🧵pin")
        // A match that is itself astral, and one right after a ZWJ family emoji, stays whole.
        let family = "👨‍👩‍👧x🧵y🧵"
        let threads = try Self.edits(family, Self.query("🧵"), "*")
        #expect(threads.map(\.range) == [9..<11, 12..<14])
        #expect(LeoReplacePlanner.apply(threads, to: family) == "👨‍👩‍👧x*y*")
        // Ranges are offsets into the whole text, across lines.
        #expect(try Self.edits("日本\r\n日本", Self.query("本"), "x").map(\.range) == [1..<2, 5..<6])
    }

    @Test func crlfLinesKeepEndings() throws {
        // Trimming trailing whitespace never eats the \r of a CRLF.
        let crlf = "a  \r\nb\t\r\nc \n\r\n"
        #expect(try Self.replaced(crlf, Self.query(#"\s+$"#, regex: true), "") == "a\r\nb\r\nc\n\r\n")
        // `$` lands before the line ending, not between \r and \n.
        #expect(try Self.replaced("x\r\ny\r\n", Self.query("$", regex: true), ";") == "x;\r\ny;\r\n")
        // `.*` and negated classes stay inside a line, including lone-CR files.
        #expect(try Self.replaced("ab\rcd\r\nef", Self.query(".*", regex: true), "Z") == "Z\rZ\r\nZ")
        #expect(try Self.replaced("a\r\nb", Self.query("[^x]+", regex: true), "Z") == "Z\r\nZ")
        // Matches never span a line break, and line-ending characters never match.
        #expect(try Self.edits("a \r\n b", Self.query(#"a\s+b"#, regex: true), "x").isEmpty)
        #expect(try Self.edits("a\r\nb", Self.query(#"\r"#, regex: true), "x").isEmpty)
        #expect(try Self.edits("a\r\nb", Self.query("\n"), "x").isEmpty)
    }

    @Test func emptyPatternPlansNothing() throws {
        #expect(try Self.edits("abc", Self.query(""), "x").isEmpty)
        #expect(try Self.edits("abc", Self.query("", regex: true), "x").isEmpty)
    }
}

struct LeoSearchGlobsTests {
    @Test func commaListTrimmed() {
        #expect(LeoSearchGlobs.parse("macos/**, docs/** ,*.swift") == ["macos/**", "docs/**", "*.swift"])
        #expect(LeoSearchGlobs.parse(" ,a,, b ,\t") == ["a", "b"])
    }

    @Test func emptyFieldIsNoGlobs() {
        #expect(LeoSearchGlobs.parse("").isEmpty)
        #expect(LeoSearchGlobs.parse("  , ,").isEmpty)
    }

    @Test func bracesAndBracketsKeepTheirCommas() {
        #expect(LeoSearchGlobs.parse("*.{ts,tsx}, src/[a,b]*") == ["*.{ts,tsx}", "src/[a,b]*"])
        #expect(LeoSearchGlobs.parse("{a,{b,c}},d") == ["{a,{b,c}}", "d"])
        // A backslash-escaped comma is part of the glob.
        #expect(LeoSearchGlobs.parse(#"a\,b, c"#) == [#"a\,b"#, "c"])
    }
}

/// A `shouldStop` that answers true from its `stopAfter`-th call on, counting every call.
private final class CallCounter: @unchecked Sendable {
    private let lock = NSLock()
    private let stopAfter: Int
    private var calls = 0

    init(stopAfter: Int) {
        self.stopAfter = stopAfter
    }

    var count: Int {
        lock.withLock { calls }
    }

    var shouldStop: @Sendable () -> Bool {
        { [self] in
            lock.withLock {
                calls += 1
                return calls >= stopAfter
            }
        }
    }
}
