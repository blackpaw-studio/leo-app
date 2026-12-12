import Foundation
import Testing

@testable import LeoKit

struct LeoMarkdownPlainTextTests {
    @Test func headingsAndInlineStylesBecomeTheirText() {
        #expect(LeoMarkdownPlainText.plain("# Title\n\nSome **bold**, *it*, ~~gone~~ and `code`.") == "Title\nSome bold, it, gone and code.")
    }

    @Test func linksKeepTheirLabel() {
        #expect(LeoMarkdownPlainText.plain("see [the docs](https://example.com)") == "see the docs")
    }

    @Test func codeBlocksAreDropped() {
        #expect(LeoMarkdownPlainText.plain("before\n\n```swift\nlet a = 1\n```\n\nafter") == "before\nafter")
    }

    @Test func listItemsGetABullet() {
        #expect(LeoMarkdownPlainText.plain("- one\n- two\n  - nested") == "• one\n• two\n• nested")
    }

    @Test func orderedListsAlsoGetABullet() {
        #expect(LeoMarkdownPlainText.plain("1. a\n2. b") == "• a\n• b")
    }

    @Test func quotesBecomeTheirTextAndRulesVanish() {
        #expect(LeoMarkdownPlainText.plain("> quoted\n\n---\n\nend") == "quoted\nend")
    }

    @Test func tableCellsAreJoinedWithMiddots() {
        #expect(LeoMarkdownPlainText.plain("| a | b |\n|---|---|\n| c | d |") == "a · b\nc · d")
    }

    @Test func plainTextPassesThroughWithItsLineBreaks() {
        #expect(LeoMarkdownPlainText.plain("just words\nacross lines") == "just words\nacross lines")
    }

    @Test func aMessageThatIsOnlyCodeShowsItsFirstNonEmptyLine() {
        #expect(LeoMarkdownPlainText.plain("```\n\n  npm test\nnpm run build\n```") == "npm test")
    }

    @Test func aMessageThatIsOnlyRulesShowsItsRawText() {
        #expect(LeoMarkdownPlainText.plain("---\n\n***") == "---\n\n***")
    }

    @Test func codeIsStillDroppedWhenThereIsOtherText() {
        #expect(LeoMarkdownPlainText.plain("```\ncode\n```\nreal text") == "real text")
    }

    @Test func overBudgetInputFallsBackToTheRawText() {
        let source = Array(repeating: "---", count: LeoMarkdownDocument.budget.maxBlocks + 1).joined(separator: "\n\n")
        #expect(LeoMarkdownPlainText.plain(source) == source)
    }
}
