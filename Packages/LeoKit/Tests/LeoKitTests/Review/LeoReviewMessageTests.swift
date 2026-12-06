import Foundation
import Testing
@testable import LeoKit

struct LeoReviewMessageTests {
    private func comment(
        _ path: String, line: Int, text: String, body: String,
        side: LeoReviewComment.Side = .new, outdated: Bool = false, order: Int = 0
    ) -> LeoReviewComment {
        LeoReviewComment(
            path: path, side: side, line: line, lineText: text, body: body,
            createdAt: Date(timeIntervalSince1970: Double(order)), isOutdated: outdated
        )
    }

    private func ok(_ result: LeoReviewMessageResult) -> String {
        guard case .ok(let s) = result else { Issue.record("expected .ok, got \(result)"); return "" }
        return s
    }

    private func format(_ comments: [LeoReviewComment], note: String = "", scope: LeoDiffScope = .allChanges) -> LeoReviewMessageResult {
        LeoReviewMessage.format(comments: comments, note: note, scope: scope, base: "main", agent: "leo")
    }

    @Test func matchesSpecFixture() {
        let comments = [
            comment("macos/…/LeoEditorTabs.swift", line: 36, text: "closed.push(tab, index: index)",
                    body: "Name this recentlyClosed? On its own `closed` reads like a Bool."),
            comment("macos/…/LeoEditorTabs.swift", line: 40, text: "tabs.remove(at: i)", body: "Why here?", order: 1),
            comment("z/Other.swift", line: 2, text: "let a = 1", body: "Unused."),
        ]
        let expected = """
        Review of your changes (All changes vs main, 2 files, 3 comments):

        <overall note>

        ## macos/…/LeoEditorTabs.swift
        - L36 (new):
          ```swift
          closed.push(tab, index: index)
          ```
          Name this recentlyClosed? On its own `closed` reads like a Bool.
        - L40 (new):
          ```swift
          tabs.remove(at: i)
          ```
          Why here?

        ## z/Other.swift
        - L2 (new):
          ```swift
          let a = 1
          ```
          Unused.
        """
        #expect(ok(format(comments, note: "<overall note>")) == expected)
    }

    @Test func singleCommentHeaderIsExactSpecBlock() {
        let c = comment("macos/…/LeoEditorTabs.swift", line: 36, text: "closed.push(tab, index: index)",
                        body: "Name this recentlyClosed? On its own `closed` reads like a Bool.")
        let out = ok(format([c], note: "<overall note>"))
        let specBlock = "## macos/…/LeoEditorTabs.swift\n- L36 (new):\n  ```swift\n  closed.push(tab, index: index)\n  ```\n  Name this recentlyClosed? On its own `closed` reads like a Bool."
        #expect(out.hasPrefix("Review of your changes (All changes vs main, 1 files, 1 comments):\n\n<overall note>\n\n"))
        #expect(out.hasSuffix(specBlock))
    }

    @Test func groupsByFileInPathOrder() {
        let out = ok(format([
            comment("b.swift", line: 1, text: "b", body: "B"),
            comment("a.swift", line: 9, text: "a9", body: "A9", order: 2),
            comment("a.swift", line: 3, text: "a3", body: "A3", order: 1),
        ]))
        let a = out.range(of: "## a.swift")!.lowerBound, b = out.range(of: "## b.swift")!.lowerBound
        #expect(a < b)
        #expect(out.range(of: "L3 ")!.lowerBound < out.range(of: "L9 ")!.lowerBound)
        #expect(out.components(separatedBy: "## a.swift").count == 2)
    }

    @Test func quotesAtMostSixLines() {
        let text = (1...9).map { "l\($0)" }.joined(separator: "\n")
        let out = ok(format([comment("a.txt", line: 1, text: text, body: "x")]))
        #expect(out.contains("l6") && !out.contains("l7"))
    }

    @Test func scopePhrases() {
        let c = [comment("a.swift", line: 1, text: "a", body: "x")]
        #expect(ok(format(c, scope: .uncommitted)).hasPrefix("Review of your changes (Uncommitted changes,"))
        #expect(ok(format(c, scope: .commit("0123456789abcdef"))).hasPrefix("Review of your changes (commit 0123456,"))
    }

    @Test func outdatedCommentStillSent() {
        let out = ok(format([comment("a.swift", line: 36, text: "gone()", body: "Where did this go?", outdated: true)]))
        #expect(out.contains("- L36 (new, outdated):"))
        #expect(out.contains("Where did this go?"))
    }

    @Test func deletedFileCommentKeepsQuote() {
        let out = ok(format([comment("old.swift", line: 4, text: "removedCall()", body: "Why delete?", side: .old)]))
        #expect(out.contains("- L4 (old):\n  ```swift\n  removedCall()\n  ```"))
    }

    @Test func multilineBodyIsIndented() {
        let out = ok(format([comment("a.swift", line: 1, text: "a", body: "one\ntwo")]))
        #expect(out.hasSuffix("  one\n  two"))
    }

    @Test func quoteContainingFenceUsesLongerFence() {
        let out = ok(format([comment("a.md", line: 1, text: "```", body: "x")]))
        #expect(out.contains("  ````markdown\n  ```\n  ````"))
    }

    @Test func over32KBDropsQuotesFromLastBackwards() {
        let big = String(repeating: "q", count: 3000)
        let comments = (0..<12).map { comment("a.swift", line: $0 + 1, text: big, body: "c\($0)", order: $0) }
        let full = ok(format(Array(comments.prefix(2))))
        #expect(full.utf8.count > 6000)
        let out = ok(format(comments))
        #expect(out.utf8.count <= LeoReviewMessage.limitBytes)
        #expect(out.contains("c11"))
        // First comment keeps its quote, the last lost it.
        #expect(out.contains("- L1 (new):\n  ```swift"))
        #expect(out.contains("- L12 (new):\n  c11"))
    }

    @Test func commentsAloneOver32KBIsTooLong() {
        let body = String(repeating: "b", count: LeoReviewMessage.limitBytes)
        #expect(format([comment("a.swift", line: 1, text: "a", body: body)]) == .tooLong)
    }

    @Test func limitCountsBytesNotCharacters() {
        let body = String(repeating: "é", count: LeoReviewMessage.limitBytes / 2 + 10)
        #expect(format([comment("a.swift", line: 1, text: "a", body: body)]) == .tooLong)
    }
}
