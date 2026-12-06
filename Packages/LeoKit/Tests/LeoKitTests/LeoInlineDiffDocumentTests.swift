import CoreGraphics
import Foundation
import Testing

@testable import LeoKit

/// The inline diff's synthesized text: one stack of context, removed and
/// added lines, with each line's old and new number.
struct LeoInlineDiffDocumentTests {
    typealias Document = LeoInlineDiffDocument

    static func document(
        old: [String] = LeoSideBySideLayoutTests.oldLines, new: [String] = LeoSideBySideLayoutTests.newLines,
        collapses: Bool = true, expanded: Set<Int> = []
    ) throws -> Document {
        try documentAndHunks(old: old, new: new, collapses: collapses, expanded: expanded).document
    }

    static func documentAndHunks(
        old: [String] = LeoSideBySideLayoutTests.oldLines, new: [String] = LeoSideBySideLayoutTests.newLines,
        collapses: Bool = true, expanded: Set<Int> = [], comments: [LeoSideBySideLayout.Comment] = []
    ) throws -> (document: Document, hunks: [LeoHunk]) {
        let text = LeoSideBySideLayoutTests.text
        guard case .hunks(let hunks) = try LeoHunkBuilder.hunks(old: text(old), new: text(new)) else {
            Issue.record("unexpected .tooLarge")
            throw CancellationError()
        }
        let options = LeoSideBySideLayout.Options(
            lineHeight: 16, headerHeight: 28, collapsesUnchanged: collapses, expanded: expanded, comments: comments)
        return (Document(hunks: hunks, oldText: text(old), newText: text(new), options: options), hunks)
    }

    @Test func contextRemovedAddedOrder() throws {
        let document = try Self.document(
            old: ["a", "b", "c", "d", "e"], new: ["a", "b", "X", "Y", "d", "e"], collapses: false)
        let shown = document.text.split(separator: "\n", omittingEmptySubsequences: false).dropLast()
        #expect(Array(shown) == ["a", "b", "c", "X", "Y", "d", "e"])
        #expect(document.lines.map(\.kind) == [.context, .context, .removed, .added, .added, .context, .context])
        #expect(document.styles.style(ofLine: 2) == .removed)
        #expect(document.styles.style(ofLine: 3) == .added)
        #expect(document.styles.style(ofLine: 1) == nil)
    }

    @Test func removalsComeBeforeAdditionsWithinAHunk() throws {
        let document = try Self.document(old: ["a", "b", "c", "d"], new: ["a", "B", "C", "d", "e"], collapses: false)
        #expect(document.lines.map(\.kind) == [.context, .removed, .removed, .added, .added, .context, .added])
        #expect(document.pairs.map(\.removed) == [1, 2])
        #expect(document.pairs.map(\.added) == [3, 4])
    }

    @Test func numbersPerColumn() throws {
        let document = try Self.document(
            old: ["a", "b", "c", "d", "e"], new: ["a", "b", "X", "Y", "d", "e"], collapses: false)
        // Context shows both numbers, a removed line its old one, an added line its new one.
        #expect(document.lines.map(\.oldNumber) == [1, 2, 3, nil, nil, 4, 5])
        #expect(document.lines.map(\.newNumber) == [1, 2, nil, 3, 4, 5, 6])
    }

    @Test func collapsedRunsHideTheirLinesAndNameThemThroughTheProjection() throws {
        let document = try Self.document()
        let collapsed = document.regions.filter(\.isCollapsed)
        #expect(!collapsed.isEmpty)
        for region in collapsed {
            #expect(document.projection.hiddenRanges.contains { $0.lines == region.lines && $0.placeholder == region.placeholder })
            // The run's lines are still in the text, numbered, so Expand reveals them in place.
            #expect(region.lines.count == region.old.count)
        }
        let expanded = try Document.document(expanding: collapsed[0].id)
        #expect(expanded.regions.first { $0.id == collapsed[0].id }?.isCollapsed == false)
        #expect(expanded.projection.hiddenRanges.count == document.projection.hiddenRanges.count - 1)
    }

    @Test func everyHunkHasAHeaderGapAboveItsFirstLine() throws {
        let (document, hunks) = try Self.documentAndHunks()
        #expect(document.hunkLines.count == hunks.count)
        for (index, line) in document.hunkLines.enumerated() {
            let gap = document.projection.gaps.first { $0.id == LeoSideBySideLayout.headerGapID(index) }
            #expect(gap?.line == line)
            #expect(gap?.height == 28)
            // The gap is above the hunk's first line (git's leading context), numbered as the hunk starts.
            #expect(document.lines[line].oldNumber == hunks[index].oldStart)
            #expect(document.lines[line].newNumber == hunks[index].newStart)
        }
    }

    @Test func aCommentGapNeitherMovesLaterHunksNorSplitsAChangeBlock() throws {
        let (plain, hunks) = try Self.documentAndHunks()
        // A comment on the second hunk's first added line ("five b" is new line 6).
        let comment = LeoSideBySideLayout.Comment(id: "c", side: .new, line: 5, height: 40)
        let (commented, _) = try Self.documentAndHunks(comments: [comment])
        #expect(commented.hunkLines.count == hunks.count)
        // Every hunk's header is above the same line, the text and the line order are the same.
        #expect(commented.hunkLines == plain.hunkLines)
        #expect(commented.text == plain.text)
        #expect(commented.lines.map(\.kind) == plain.lines.map(\.kind))
        // The box itself opens in the projection, after its line.
        let gap = try #require(commented.projection.gaps.first { $0.id == LeoSideBySideLayout.commentGapID("c") })
        #expect(gap.height == 40)
        let above = try #require(commented.lines.firstIndex { $0.newNumber == 6 })
        #expect(gap.line == above + 1)
    }

    @Test func missingTrailingNewlineStillEndsEveryLineWithOne() throws {
        guard case .hunks(let hunks) = try LeoHunkBuilder.hunks(old: "a\nb", new: "a\nc") else { return }
        let document = Document(
            hunks: hunks, oldText: "a\nb", newText: "a\nc",
            options: .init(lineHeight: 16, headerHeight: 28, collapsesUnchanged: false))
        #expect(document.text == "a\nb\nc\n")
        #expect(document.lines.count == 3)
    }
}

extension LeoInlineDiffDocumentTests.Document {
    fileprivate static func document(expanding id: Int) throws -> Self {
        try LeoInlineDiffDocumentTests.document(expanded: [id])
    }
}
