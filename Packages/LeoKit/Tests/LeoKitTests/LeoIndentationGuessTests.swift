import Testing

@testable import LeoKit

struct LeoIndentationGuessTests {
    @Test func fourSpaceNesting() {
        let text = "func a() {\n    if x {\n        y()\n    }\n}\n"
        #expect(LeoIndentationGuess.guess(text) == .spaces(4))
    }

    @Test func twoSpaceNesting() {
        let text = "a:\n  b:\n    c: 1\n  d: 2\n"
        #expect(LeoIndentationGuess.guess(text) == .spaces(2))
    }

    @Test func tabsWinWhenMostIndentedLinesUseThem() {
        let text = "func a() {\n\tif x {\n\t\ty()\n\t}\n}\n"
        #expect(LeoIndentationGuess.guess(text) == .tabs)
    }

    @Test func aCRLFFileIsGuessedLikeItsLFTwin() {
        // Swift reads "\r\n" as one Character, so a split on "\n" never sees these breaks.
        let tabs = "func a() {\r\n\tif x {\r\n\t\ty()\r\n\t}\r\n}\r\n"
        #expect(LeoIndentation.tabs == LeoIndentationGuess.guess(tabs))
        let spaces = "a:\r\n  b:\r\n    c: 1\r\n\r\n  d: 2\r\n"
        #expect(LeoIndentationGuess.guess(spaces) == .spaces(2))
    }

    @Test func noIndentationFallsBackToTheDefault() {
        #expect(LeoIndentationGuess.guess("a\nb\n") == .spaces(4))
        #expect(LeoIndentationGuess.guess("a\nb\n", fallback: .tabs) == .tabs)
    }

    @Test func aContinuationLineDoesNotOutvoteTheRealStep() {
        // One odd 6-space alignment line among 4-space steps.
        let text = "a {\n    b {\n        c\n    }\n    d {\n        e\n    }\n      f\n}\n"
        #expect(LeoIndentationGuess.guess(text) == .spaces(4))
    }

    @Test func onlyTheFirstThousandLinesAreRead() {
        let tabbedTail = String(repeating: "\tx\n", count: 5000)
        let text = String(repeating: "a\n", count: 1000) + tabbedTail
        #expect(LeoIndentationGuess.guess(text) == .spaces(4), "the tail past line 1000 is ignored")
    }

    @Test func labels() {
        #expect(LeoIndentation.spaces(4).label == "Spaces: 4")
        #expect(LeoIndentation.tabs.label == "Tabs")
    }
}
