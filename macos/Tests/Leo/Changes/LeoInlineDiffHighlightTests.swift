import AppKit
import Foundation
import LeoSyntax
import Testing

@testable import Ghostty
@testable import LeoKit

/// The inline diff's colours come from each line's own version, not from a
/// parse of the interleaved text: a removed `"""` followed by the added line
/// would otherwise flip the string state for the rest of the file.
@MainActor
struct LeoInlineDiffHighlightTests {
    private static let oldLines = ["a = 1", "x = \"\"\"", "b = 2", "c = 3"]
    private static let newLines = ["a = 1", "x = 5", "b = 2", "c = 3"]

    /// Paints `token` over `length` characters from `column` of `line` of `buffer`.
    private static func paint(_ buffer: LeoEditorBuffer, line: Int, column: Int, length: Int, token: LeoSyntaxToken) {
        let start = buffer.lineIndex.range(ofLine: line)!.lowerBound + column
        _ = buffer.syntaxDecorator.replace(in: NSRange(location: start, length: length), with: [
            LeoColourSpan(range: NSRange(location: start, length: length), token: token),
        ])
    }

    @Test func eachLineKeepsItsOwnVersionsColours() throws {
        let (old, new) = (LeoDiffFixtures.text(Self.oldLines), LeoDiffFixtures.text(Self.newLines))
        let oldBuffer = LeoEditorBuffer(text: old)
        let newBuffer = LeoEditorBuffer(text: new)
        // As the old text parses: the docstring opener, then everything after it is string.
        Self.paint(oldBuffer, line: 1, column: 4, length: 3, token: .string)
        Self.paint(oldBuffer, line: 3, column: 4, length: 1, token: .string)
        // As the new text parses: a number, and the last line's number is a number.
        Self.paint(newBuffer, line: 1, column: 4, length: 1, token: .number)
        Self.paint(newBuffer, line: 3, column: 4, length: 1, token: .number)

        let hunks = LeoDiffFixtures.hunks(old: old, new: new)
        let inline = LeoInlineDiffViewController(
            host: .init(expandRegion: { _ in }, makeOrigins: { _ in nil }), headerHeight: 30)
        _ = inline.view
        inline.show(.init(
            path: "demo.py", hunks: hunks, oldText: old, newText: new,
            options: .init(lineHeight: 16, headerHeight: 30, collapsesUnchanged: false), oldBuffer: oldBuffer, newBuffer: newBuffer))
        let document = try #require(inline.document)
        let removed = try #require(document.lines.firstIndex { $0.kind == .removed })
        let added = try #require(document.lines.firstIndex { $0.kind == .added })
        let after = try #require(document.lines.firstIndex { $0.newNumber == 4 })
        let theme = newBuffer.theme

        #expect(inline.foregroundColor(ofLine: removed, column: 4) == theme.color(for: .string), "removed: the old version's colour")
        #expect(inline.foregroundColor(ofLine: added, column: 4) == theme.color(for: .number), "added: the new version's colour")
        #expect(inline.foregroundColor(ofLine: after, column: 4) == theme.color(for: .number), "after the hunk: not the old string state")
    }
}

/// A long file's diff opened straight in Inline: the side-by-side views are
/// never laid out, so nothing but the start of each version was ever painted.
/// Lines scrolled to far down are coloured on arrival all the same.
@MainActor
struct LeoInlineDiffFarHighlightTests {
    private static let lineCount = 4_000
    /// 1-based, far past the highlighter's padded first window.
    private static let changedLine = 3_500

    @Test func linesFarPastWhatWasPaintedGetColourWhenScrolledTo() async throws {
        let old = (1...Self.lineCount).map { "let value\($0) = compute(\($0)) // unchanged" }
        var new = old
        new[Self.changedLine - 1] = "let changed\(Self.changedLine) = faster(\(Self.changedLine)) // changed"
        let rig = LeoDiffViewRig(size: NSSize(width: 1000, height: 420))
        defer { Task { await rig.close() } }
        // Straight to Inline: the side-by-side views are never shown.
        rig.controller.setViewMode(.inline)
        rig.controller.show(LeoDiffFixtures.content(old: LeoDiffFixtures.text(old), new: LeoDiffFixtures.text(new)))
        let inline = rig.controller.inline
        let oldBuffer = try #require(rig.controller.oldSide).buffer
        let newBuffer = try #require(rig.controller.newSide).buffer
        let theme = newBuffer.theme

        inline.showHunk(0)
        rig.controller.view.layoutSubtreeIfNeeded()
        // The highlighters' own scheduler runs to the end: no waiting on a clock.
        await oldBuffer.highlighting.settled()
        await newBuffer.highlighting.settled()

        let document = try #require(inline.document)
        let removed = try #require(document.lines.firstIndex { $0.kind == .removed })
        let added = try #require(document.lines.firstIndex { $0.kind == .added })
        #expect(document.lines[removed].oldNumber == Self.changedLine)
        #expect(inline.foregroundColor(ofLine: removed, column: 0) == theme.color(for: .keyword), "removed line, `let`")
        #expect(inline.foregroundColor(ofLine: added, column: 0) == theme.color(for: .keyword), "added line, `let`")
    }
}
