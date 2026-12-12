import Foundation
import Testing

@testable import LeoKit

struct LeoChatMarkdownTests {
    private func blocks(_ text: String) -> [LeoMarkdownBlock]? {
        if case .blocks(let document) = LeoChatMarkdown.content(text) { document.blocks } else { nil }
    }

    private func allRuns(_ blocks: [LeoMarkdownBlock]) -> [LeoMarkdownRun] {
        blocks.flatMap { block -> [LeoMarkdownRun] in
            switch block {
            case .paragraph(let runs), .heading(_, let runs): runs
            case .list(let list): list.items.flatMap(allRuns)
            case .quote(let inner): allRuns(inner)
            case .table(let table): (table.header + table.rows.flatMap { $0 }).flatMap { $0 }
            case .code, .rule: []
            }
        }
    }

    @Test(arguments: ["just words", "two\nlines", "para one\n\npara two with **bold** and https://example.com"])
    func plainTextStaysInlineAndMatchesTheClassicRendering(_ text: String) {
        guard case .inline(let attributed) = LeoChatMarkdown.content(text) else {
            Issue.record("expected inline for \(text)"); return
        }
        #expect(attributed == LeoChatText.attributed(text))
    }

    @Test func theFixtureRendersAsBlocks() {
        #expect(blocks(LeoChatMarkdownFixture.allBlocks) != nil)
    }

    @Test func aBareURLIsLinkedInAListButNotInCode() throws {
        let list = try #require(blocks("- see https://example.com/x now"))
        let linked = allRuns(list).filter { $0.link != nil }
        #expect(linked.map(\.text) == ["https://example.com/x"])
        #expect(linked.first?.link == URL(string: "https://example.com/x"))

        let inlineCode = try #require(blocks("# T\n\n- run `curl https://example.com`"))
        #expect(allRuns(inlineCode).allSatisfy { $0.link == nil })

        let fenced = try #require(blocks("```\nhttps://example.com\n```"))
        #expect(allRuns(fenced).isEmpty)
        #expect(fenced == [.code(language: nil, text: "https://example.com")])
    }

    @Test func aMarkdownLinkIsNotDoubleLinked() throws {
        let list = try #require(blocks("- [https://example.com](https://example.com/x)"))
        let linked = allRuns(list).filter { $0.link != nil }
        #expect(linked.count == 1)
        #expect(linked.first?.link == URL(string: "https://example.com/x"))
    }

    @Test func taskMarkersBecomeBallotBoxes() throws {
        let list = try #require(blocks("- [ ] open\n- [x] done\n- [X] shouted"))
        let text = allRuns(list).map(\.text)
        #expect(text == ["☐ open", "☑ done", "☑ shouted"])
    }

    @Test func aBracketedItemThatIsNotATaskIsUntouched() throws {
        let list = try #require(blocks("- [note] keep\n- [] empty"))
        #expect(allRuns(list).map(\.text) == ["[note] keep", "[] empty"])
    }

    @Test func overBudgetFallsBackToInline() {
        let source = Array(repeating: "---", count: LeoMarkdownDocument.chatBudget.maxBlocks + 1).joined(separator: "\n\n")
        guard case .inline(let attributed) = LeoChatMarkdown.content(source) else {
            Issue.record("expected inline fallback"); return
        }
        #expect(attributed == LeoChatText.attributed(source))
    }

    @Test func tablesOverTheCellBudgetFallBackToInline() {
        let cells = LeoMarkdownDocument.chatBudget.maxTableCells
        let header = "| a | b |\n|---|---|\n"
        let source = header + Array(repeating: "| x | y |", count: cells / 2 + 1).joined(separator: "\n")
        if case .blocks = LeoChatMarkdown.content(source) { Issue.record("expected inline fallback") }
    }

    @Test(arguments: ["[x](file:///etc/passwd)", "[x](javascript:alert(1))", "![x](javascript:alert(1))", "file:///etc/passwd"])
    func disallowedSchemesNeverLinkInBlocks(_ source: String) throws {
        let list = try #require(blocks("# T\n\n- " + source))
        #expect(allRuns(list).allSatisfy { $0.link == nil })
    }

    @Test func softBreaksStayLineBreaksInBlocks() throws {
        let list = try #require(blocks("# T\n\nline one\nline two"))
        #expect(allRuns(list).map(\.text).joined() == "T" + "line one\nline two")
    }

    @Test func anImageInInlineTextBecomesAnAltLabelledLink() {
        let attributed = LeoChatText.attributed("see ![the chart](https://example.com/c.png)")
        let linked = attributed.runs.filter { $0.link != nil }
        #expect(linked.count == 1)
        #expect(linked.first.map { String(attributed[$0.range].characters) } == "the chart")
    }
}

struct LeoChatMarkdownBudgetAndTaskTests {
    @Test func chatBubblesHaveASmallerBudgetThanDocumentViewers() {
        #expect(LeoMarkdownDocument.chatBudget.maxBlocks < LeoMarkdownDocument.budget.maxBlocks)
        #expect(LeoMarkdownDocument.chatBudget.maxTableCells < LeoMarkdownDocument.budget.maxTableCells)
        #expect(LeoMarkdownDocument.chatBudget == .init(maxBlocks: 200, maxTableCells: 400))
    }

    @Test func aDocumentBetweenTheTwoBudgetsFitsAViewerButNotABubble() {
        let blocks = LeoMarkdownDocument.chatBudget.maxBlocks + 1
        let document = LeoMarkdownDocument(blocks: [LeoMarkdownBlock](repeating: .rule, count: blocks))
        #expect(!document.exceedsBudget)
        #expect(document.exceeds(LeoMarkdownDocument.chatBudget))
    }

    @Test func aTableOverTheBubbleCellBudgetFallsBackToInline() {
        let rows = LeoMarkdownDocument.chatBudget.maxTableCells / 2
        let source = "| a | b |\n|---|---|\n" + Array(repeating: "| x | y |", count: rows).joined(separator: "\n")
        if case .blocks = LeoChatMarkdown.content(source) { Issue.record("expected the inline fallback") }
    }

    @Test func aTaskItemIsRecognisedByItsGlyphAndAnythingElseIsNot() throws {
        guard case .blocks(let document) = LeoChatMarkdown.content("- [ ] open\n- [x] done\n- plain\n- ☐ typed glyph") else {
            Issue.record("expected blocks"); return
        }
        guard case .list(let list)? = document.blocks.first else { Issue.record("expected a list"); return }
        #expect(list.items.map(LeoChatMarkdown.isTaskItem) == [true, true, false, true])
    }
}

struct LeoChatMarkdownBlankBlockTests {
    @Test func aTextBlockNeverEndsInANewline() throws {
        guard case .blocks(let document) = LeoChatMarkdown.content(LeoChatMarkdownFixture.allBlocks) else {
            Issue.record("expected blocks"); return
        }
        for block in document.blocks {
            if case .paragraph(let runs) = block {
                #expect(!(runs.last?.text.hasSuffix("\n") ?? false), "trailing newline in \(runs)")
            }
        }
    }

    @Test func noBlockIsEmptyText() throws {
        guard case .blocks(let document) = LeoChatMarkdown.content(LeoChatMarkdownFixture.allBlocks) else {
            Issue.record("expected blocks"); return
        }
        for block in document.blocks {
            if case .paragraph(let runs) = block {
                #expect(!runs.map(\.text).joined().trimmingCharacters(in: .whitespacesAndNewlines).isEmpty, "blank paragraph \(runs)")
            }
        }
    }
}
