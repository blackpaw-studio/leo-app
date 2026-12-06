import Foundation
import Testing
@testable import LeoKit

struct LeoReviewAnchorTests {
    /// A one-hunk diff whose new side is `lines` (all context), so old and new numbering agree.
    private func diff(_ lines: [String], path: String = "a.swift") throws -> LeoFileDiff {
        let body = lines.map { " \($0)" }.joined(separator: "\n")
        let text = """
        diff --git a/\(path) b/\(path)
        index 1111111..2222222 100644
        --- a/\(path)
        +++ b/\(path)
        @@ -1,\(lines.count) +1,\(lines.count) @@
        \(body)

        """
        return try #require(try LeoUnifiedDiffParser.parse(Data(text.utf8)).first)
    }

    private func numbered(_ count: Int, replacing overrides: [Int: String] = [:]) -> [String] {
        (1...count).map { overrides[$0] ?? "line \($0)" }
    }

    private func comment(line: Int, text: String, before: [String] = [], after: [String] = [], side: LeoReviewComment.Side = .new) -> LeoReviewComment {
        LeoReviewComment(path: "a.swift", side: side, line: line, lineText: text, contextBefore: before, contextAfter: after, body: "b")
    }

    @Test func unmovedLineStaysResolved() throws {
        let d = try diff(numbered(60))
        let out = LeoReviewAnchor.resolve(comment(line: 10, text: "line 10"), in: d)
        #expect(out.line == 10 && !out.isOutdated)
    }

    @Test func lineMovedBy20Resolves() throws {
        let d = try diff(numbered(60, replacing: [10: "other", 30: "target"]))
        let out = LeoReviewAnchor.resolve(comment(line: 10, text: "target"), in: d)
        #expect(out.line == 30 && !out.isOutdated)
    }

    @Test func lineMovedBeyond20ResolvesByContext() throws {
        let d = try diff(numbered(80, replacing: [10: "other", 50: "target", 49: "above", 51: "below"]))
        let c = comment(line: 10, text: "target", before: ["line 48", "above"], after: ["below"])
        let out = LeoReviewAnchor.resolve(c, in: d)
        #expect(out.line == 50 && !out.isOutdated)
    }

    @Test func movedBeyond20WithoutMatchingContextIsOutdated() throws {
        let d = try diff(numbered(80, replacing: [10: "other", 50: "target"]))
        let c = comment(line: 10, text: "target", before: ["above"], after: ["below"])
        let out = LeoReviewAnchor.resolve(c, in: d)
        #expect(out.isOutdated && out.line == 10)
    }

    @Test func deletedLineIsOutdated() throws {
        let d = try diff(numbered(40, replacing: [10: "changed"]))
        let out = LeoReviewAnchor.resolve(comment(line: 10, text: "gone"), in: d)
        #expect(out.isOutdated && out.line == 10)
    }

    @Test func missingDiffIsOutdated() {
        #expect(LeoReviewAnchor.resolve(comment(line: 3, text: "x"), in: nil).isOutdated)
    }

    @Test func duplicateTextPicksNearest() throws {
        let d = try diff(numbered(40, replacing: [8: "dup", 14: "dup", 12: "z"]))
        let out = LeoReviewAnchor.resolve(comment(line: 12, text: "dup"), in: d)
        #expect(out.line == 14)
    }

    @Test func duplicateWithMatchingContextBeatsNearerDuplicate() throws {
        // Three lines inserted above; the inserted `}` lands on the old position, the real one moved to 13.
        let new = ["line 1", "line 2", "line 3", "line 4", "line 5", "line 6", "line 7",
                   "i1", "i2", "}", "line 8", "line 9", "}", "line 11", "line 12"]
        let c = comment(line: 10, text: "}", before: ["line 8", "line 9"], after: ["line 11", "line 12"])
        let out = LeoReviewAnchor.resolve(c, in: try diff(new))
        #expect(out.line == 13 && !out.isOutdated)
    }

    @Test func resolvedCommentClearsOutdatedFlag() throws {
        var c = comment(line: 5, text: "line 5")
        c.isOutdated = true
        #expect(!LeoReviewAnchor.resolve(c, in: try diff(numbered(10))).isOutdated)
    }

    @Test func oldSideResolvesAgainstRemovedLines() throws {
        let text = """
        diff --git a/a.swift b/a.swift
        index 1111111..2222222 100644
        --- a/a.swift
        +++ b/a.swift
        @@ -3,2 +3,1 @@
         keep
        -removed
        """
        let d = try #require(try LeoUnifiedDiffParser.parse(Data((text + "\n").utf8)).first)
        let out = LeoReviewAnchor.resolve(comment(line: 9, text: "removed", side: .old), in: d)
        #expect(out.line == 4 && !out.isOutdated)
    }

    @Test func snapshotCapturesTextAndTwoLinesOfContext() throws {
        let d = try diff(numbered(10))
        let s = try #require(LeoReviewAnchor.snapshot(line: 5, side: .new, in: d))
        #expect(s.text == "line 5")
        #expect(s.before == ["line 3", "line 4"])
        #expect(s.after == ["line 6", "line 7"])
        #expect(LeoReviewAnchor.snapshot(line: 99, side: .new, in: d) == nil)
    }
}
