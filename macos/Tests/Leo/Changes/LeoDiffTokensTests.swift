import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Intra-line highlights: only where a few words changed in a line, and in
/// CRLF files too.
@MainActor
struct LeoDiffTokensTests {
    private func changedPair(old: String, new: String) -> [LeoSideBySideLayout.Pair] {
        [LeoSideBySideLayout.Pair(old: 0, new: 0, isChange: true)]
    }

    @Test func aMostlyRewrittenLineGetsNoHighlights() {
        let old = "/// The buffer as of the last `edit` (the view owns the live text, so\n"
        let new = "/// The text, its undo and colours, shared by every view of the document\n"
        let tokens = LeoDiffTokens.tokens(for: changedPair(old: old, new: new), old: old, new: new)
        #expect(tokens.old.isEmpty && tokens.new.isEmpty)
    }

    @Test func aFewChangedWordsAreHighlighted() {
        let old = "let value120 = compute(120) // unchanged\n"
        let new = "let value120 = computeFaster(120) // changed\n"
        let tokens = LeoDiffTokens.tokens(for: changedPair(old: old, new: new), old: old, new: new)
        #expect(tokens.old[0]?.ranges.isEmpty == false)
        #expect(tokens.new[0]?.ranges.isEmpty == false)
    }

    @Test func crlfLinesAreHighlighted() throws {
        let old = "let value120 = compute(120) // unchanged\r\nlet next = 1\r\n"
        let new = "let value120 = computeFaster(120) // changed\r\nlet next = 1\r\n"
        let tokens = LeoDiffTokens.tokens(for: changedPair(old: old, new: new), old: old, new: new)
        let entry = try #require(tokens.new[0])

        // The view's paragraph keeps its CRLF.
        let decorator = LeoDiffSideDecorator(lineHeight: 16, tokenFill: .green)
        decorator.lineIndex = { LeoLineIndex(new) }
        _ = decorator.setTokens([0: entry])
        let paragraph = NSMutableAttributedString(string: "let value120 = computeFaster(120) // changed\r\n")
        decorator.decorate(paragraph, at: NSRange(location: 0, length: paragraph.length))
        var filled = 0
        paragraph.enumerateAttribute(.backgroundColor, in: NSRange(location: 0, length: paragraph.length)) { value, range, _ in
            if value != nil { filled += range.length }
        }
        #expect(filled > 0)
    }
}
