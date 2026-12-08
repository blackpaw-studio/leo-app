import Foundation
import Testing

@testable import LeoKit

/// Inline hidden ranges (folds): the lines vanish into the line above, the
/// host line, with no row of their own.
struct LeoTextProjectionInlineTests {
    private static func numbered(_ count: Int) -> String {
        (0..<count).map { "L\($0)" }.joined(separator: "\n")
    }

    private static func start(_ line: Int, in text: String) -> Int {
        LeoLineIndex(text).range(ofLine: line)!.lowerBound
    }

    private static func edit(
        _ projection: LeoTextProjection, in text: String, replacing range: Range<Int>, with replacement: String
    ) -> LeoTextProjection {
        projection.applying(LeoLineEdit(range: range, replacement: replacement), in: LeoLineIndex(text))
    }

    private static let text = numbered(30)
    /// Lines 13...15 fold into host line 12.
    private static let fold = LeoTextProjection([.hidden(lines: 13..<16, placeholder: "", presentation: .inline)])

    @Test("an inline range has no display row: line 12's row is followed by line 16's")
    func inlineRangeHasNoDisplayRow() {
        let rows = (11...17).map(Self.fold.displayRow(forLine:))
        #expect(rows == [11, 12, 12, 12, 12, 13, 14])
        #expect(Self.fold.role(ofLine: 12) == .visible)
        for line in 13...15 {
            #expect(Self.fold.role(ofLine: line) == .hidden(Self.fold.hiddenRanges[0]))
        }
        #expect(Self.fold.role(ofLine: 16) == .visible)
        #expect(Self.fold.inlineFold(endingAfterLine: 12) == Self.fold.hiddenRanges[0])
        #expect(Self.fold.inlineFold(endingAfterLine: 11) == nil)
    }

    @Test("rows skip an inline range")
    func lineForDisplayRowSkipsInline() {
        #expect((10...15).map(Self.fold.line(forDisplayRow:)) == [10, 11, 12, 16, 17, 18])
    }

    @Test("a row range after an inline one counts both")
    func rowAndInlineMixOutermostWins() {
        let mixed = LeoTextProjection([
            .hidden(lines: 3..<6, placeholder: "row"),
            .hidden(lines: 13..<16, placeholder: "", presentation: .inline),
            .hidden(lines: 14..<20, placeholder: "inner row"),
        ])
        #expect(mixed.hiddenRanges.count == 2)
        #expect(mixed.displayRow(forLine: 6) == 4)
        #expect(mixed.displayRow(forLine: 12) == 10)
        #expect(mixed.displayRow(forLine: 16) == 11)
        #expect(mixed.line(forDisplayRow: 4) == 6)
        #expect(mixed.line(forDisplayRow: 11) == 16)
    }

    @Test("lines inserted above move the inline range")
    func insertAboveShiftsInline() {
        let moved = Self.edit(Self.fold, in: Self.text, replacing: 0..<0, with: "new\n")
        #expect(moved.hiddenRanges.map(\.lines) == [14..<17])
        #expect(moved.hiddenRanges[0].presentation == .inline)
    }

    @Test("a line inserted inside the body grows the inline range")
    func insertInsideBodyGrowsInline() {
        let grown = Self.edit(Self.fold, in: Self.text, replacing: Self.start(14, in: Self.text)..<Self.start(14, in: Self.text), with: "x\n")
        #expect(grown.hiddenRanges.map(\.lines) == [13..<17])
    }

    @Test("deleting the host line drops the inline range")
    func deletingHostLineDropsInline() {
        let dropped = Self.edit(Self.fold, in: Self.text, replacing: Self.start(12, in: Self.text)..<Self.start(13, in: Self.text), with: "")
        #expect(dropped.hiddenRanges.isEmpty)
    }

    @Test("joining the host line to the body drops the inline range")
    func joiningHostToBodyDropsInline() {
        let end = Self.start(13, in: Self.text)
        let dropped = Self.edit(Self.fold, in: Self.text, replacing: (end - 1)..<end, with: "")
        #expect(dropped.hiddenRanges.isEmpty)
    }

    @Test("typing at the end of the host line keeps the inline range")
    func typingInHostKeepsInline() {
        let end = Self.start(13, in: Self.text) - 1
        let kept = Self.edit(Self.fold, in: Self.text, replacing: end..<end, with: " x")
        #expect(kept.hiddenRanges.map(\.lines) == [13..<16])
    }

    @Test("Return at the end of the host line drops the inline range: the blank line must not become its host")
    func returnAtHostEndDropsFold() {
        let end = Self.start(13, in: Self.text) - 1
        for inserted in ["\n", "\n    "] {
            let dropped = Self.edit(Self.fold, in: Self.text, replacing: end..<end, with: inserted)
            #expect(dropped.hiddenRanges.isEmpty)
        }
    }

    @Test("Return in the middle of the host line keeps the inline range under the split-off tail")
    func returnInsideHostKeepsFold() {
        let middle = Self.start(12, in: Self.text) + 1
        let kept = Self.edit(Self.fold, in: Self.text, replacing: middle..<middle, with: "\n")
        #expect(kept.hiddenRanges.map(\.lines) == [14..<17])
    }

    @Test("folding or unfolding an inline range redisplays its host line too: the host's row draws the marker")
    func inlineChangeIncludesHostLine() {
        #expect(Self.fold.changedLines(from: .identity) == [12..<16])
        #expect(LeoTextProjection.identity.changedLines(from: Self.fold) == [12..<16])
        let row = LeoTextProjection([.hidden(lines: 13..<16, placeholder: "")])
        #expect(Self.fold.changedLines(from: row) == [12..<16])
    }
}
