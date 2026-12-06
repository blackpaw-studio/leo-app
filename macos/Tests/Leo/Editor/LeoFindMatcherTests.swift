import Foundation
import Testing

@testable import Ghostty

struct LeoFindMatcherTests {
    private func ranges(_ query: LeoFindQuery, in text: String) -> [NSRange] {
        LeoFindMatcher.search(query, in: text).ranges
    }

    @Test func literalModeTreatsRegexCharactersAsText() {
        let found = ranges(LeoFindQuery(text: "a.b"), in: "a.b axb")
        #expect(found == [NSRange(location: 0, length: 3)])
    }

    @Test func regexModeMatchesAPattern() {
        let found = ranges(LeoFindQuery(text: "a.b", isRegex: true), in: "a.b axb")
        #expect(found.map(\.location) == [0, 4])
    }

    @Test func matchCaseIsOffUnlessAaIsOn() {
        #expect(ranges(LeoFindQuery(text: "foo"), in: "Foo foo").count == 2)
        #expect(ranges(LeoFindQuery(text: "foo", matchesCase: true), in: "Foo foo") == [NSRange(location: 4, length: 3)])
    }

    @Test func wholeWordSkipsMatchesInsideWords() {
        let found = ranges(LeoFindQuery(text: "tab", wholeWord: true), in: "tab tabs stab tab")
        #expect(found.map(\.location) == [0, 14])
    }

    @Test func caretAndDollarMatchPerLineInRegexMode() {
        let found = ranges(LeoFindQuery(text: "^x", isRegex: true), in: "x\nx\ny")
        #expect(found.map(\.location) == [0, 2])
    }

    @Test func aCaptureGroupFeedsTheReplacementTemplate() {
        let query = LeoFindQuery(text: #"(\w+)\.(insert|remove)"#, isRegex: true)
        let text = "tabs.insert(x)"
        let range = NSRange(location: 0, length: 11)
        #expect(LeoFindMatcher.replacement(for: range, of: text, query: query, with: "store.$2($1)") == "store.insert(tabs)")
    }

    @Test func aDollarIsLiteralUnlessRegexIsOn() {
        let text = "price"
        let range = NSRange(location: 0, length: 5)
        let literal = LeoFindQuery(text: "price")
        #expect(LeoFindMatcher.replacement(for: range, of: text, query: literal, with: "$1 \\n") == "$1 \\n")
        let regex = LeoFindQuery(text: "(pr)ice", isRegex: true)
        #expect(LeoFindMatcher.replacement(for: range, of: text, query: regex, with: "$1") == "pr")
    }

    @Test func aBrokenPatternIsAnErrorNotNoMatches() {
        guard case .invalid = LeoFindMatcher.search(LeoFindQuery(text: "(", isRegex: true), in: "a(b") else {
            Issue.record("expected an invalid pattern")
            return
        }
        #expect(LeoEditorFindResult.invalid("x").summary(current: nil) == "Invalid pattern")
        #expect(LeoFindMatcher.search(LeoFindQuery(), in: "abc") == .empty)
    }

    @Test func moreThanTenThousandMatchesCapAndSayTenThousandPlus() {
        let text = String(repeating: "a", count: LeoFindMatcher.cap + 1)
        let result = LeoFindMatcher.search(LeoFindQuery(text: "a"), in: text)
        #expect(result.ranges.count == LeoFindMatcher.cap)
        #expect(result.summary(current: nil) == "10,000+")
        #expect(LeoFindMatcher.search(LeoFindQuery(text: "a"), in: "aaa").summary(current: 1) == "2 of 3")
        #expect(LeoFindMatcher.search(LeoFindQuery(text: "z"), in: "aaa").summary(current: nil) == "No results")
    }

    @Test func aCancelledSearchStopsEarly() async {
        let text = String(repeating: "a", count: 5_000)
        let task = Task {
            // Searches only once it is cancelled, so cancellation is certain.
            while !Task.isCancelled { await Task.yield() }
            return LeoFindMatcher.search(LeoFindQuery(text: "a"), in: text)
        }
        task.cancel()
        #expect(await task.value.ranges.count < 5_000)
    }

    @Test func anEmptyMatchIsAMatch() {
        let found = ranges(LeoFindQuery(text: "^", isRegex: true), in: "a\nb")
        #expect(found == [NSRange(location: 0, length: 0), NSRange(location: 2, length: 0)])
    }

    @Test func anEmptyMatchNeverSplitsAComposedCharacter() {
        let found = ranges(LeoFindQuery(text: "x*", isRegex: true), in: "a\u{1F600}b")
        // Positions 0, 1, 3 and 4: never 2, inside the emoji's surrogate pair.
        #expect(found.map(\.location) == [0, 1, 3, 4])
    }

    @Test func replacementsIncludeEmptyMatches() {
        let pairs = LeoFindMatcher.replacements(for: LeoFindQuery(text: "^", isRegex: true), in: "a\nb", with: "> ")
        #expect(pairs.map(\.range) == [NSRange(location: 0, length: 0), NSRange(location: 2, length: 0)])
        #expect(pairs.map(\.replacement) == ["> ", "> "])
    }
}
