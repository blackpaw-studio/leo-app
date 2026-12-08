import Foundation
import Testing

@testable import LeoKit

struct LeoFoldModelTests {
    /// 40 numbered lines: "L0\nL1\n…". Edits address text by line.
    private static let text = (0..<40).map { "L\($0)" }.joined(separator: "\n")

    private static func start(_ line: Int) -> Int {
        LeoLineIndex(text).range(ofLine: line)!.lowerBound
    }

    private static func end(_ line: Int) -> Int {
        // Before the line's terminator.
        LeoLineIndex(text).range(ofLine: line)!.upperBound - 1
    }

    private static func range(_ start: Int, _ end: Int, hidesClosing: Bool = true) -> LeoFoldRange {
        LeoFoldRange(startLine: start, endLine: end, hidesClosingLine: hidesClosing)
    }

    private static func applying(_ model: LeoFoldModel, replacing range: Range<Int>, with text: String) -> LeoFoldModel {
        model.applying(LeoLineEdit(range: range, replacement: text), in: LeoLineIndex(Self.text))
    }

    // MARK: - LeoFoldRange.make

    @Test("the closing line hides only when it holds nothing but delimiters")
    func closingBraceLineHiddenOnlyWhenDelimitersOnly() throws {
        for closing in ["}", "  }", "\t})", "]),", "};", "}\r"] {
            let range = try #require(LeoFoldRange.make(startLine: 12, endLine: 14, closingLineText: closing))
            #expect(range.hidesClosingLine, "\(closing.debugDescription) hides")
            #expect(range.hiddenLines == 13..<15)
        }
        for closing in ["} else {", "end", "", "  ", "}) { x }", "},,"] {
            let range = try #require(LeoFoldRange.make(startLine: 12, endLine: 14, closingLineText: closing))
            #expect(!range.hidesClosingLine, "\(closing.debugDescription) stays")
            #expect(range.hiddenLines == 13..<14)
        }
    }

    @Test("a block needs at least one body line to fold")
    func twoLineBlockNotFoldable() {
        #expect(LeoFoldRange.make(startLine: 12, endLine: 13, closingLineText: "}") == nil)
        #expect(LeoFoldRange.make(startLine: 12, endLine: 12, closingLineText: "}") == nil)
        #expect(LeoFoldRange.make(startLine: 12, endLine: 14, closingLineText: "} else {")?.bodyLineCount == 1)
        #expect(LeoFoldRange.make(startLine: 12, endLine: 14, closingLineText: "}")?.bodyLineCount == 1)
        #expect(LeoFoldRange.make(startLine: 12, endLine: 20, closingLineText: "}")?.bodyLineCount == 7)
    }

    // MARK: - Fold and unfold

    @Test("folding at a line picks the innermost unfolded range holding it")
    func foldAtCaretPicksInnermost() {
        let model = LeoFoldModel(ranges: [Self.range(2, 30), Self.range(5, 20), Self.range(8, 12)])
        #expect(model.folding(at: 10).folded == [8])
        #expect(model.folding(at: 15).folded == [5])
        #expect(model.folding(at: 25).folded == [2])
        #expect(model.folding(at: 35).folded.isEmpty)
        // The header line itself belongs to its own range.
        #expect(model.folding(at: 5).folded == [5])
        // A folded header: fold again folds the parent.
        #expect(model.folding(at: 8).folding(at: 8).folded == [5, 8])
    }

    @Test("unfolding at a line opens the innermost folded range holding it")
    func unfoldingAtLine() {
        let model = LeoFoldModel(ranges: [Self.range(2, 30), Self.range(5, 20)]).foldingAll()
        #expect(model.unfolding(at: 5).folded == [2])
        #expect(model.unfolding(at: 2).folded == [5])
        #expect(model.unfolding(at: 35) == model)
    }

    @Test("toggling flips the fold on a header line and ignores other lines")
    func togglingStartLine() {
        let model = LeoFoldModel(ranges: [Self.range(5, 9)])
        #expect(model.toggling(startLine: 5).folded == [5])
        #expect(model.toggling(startLine: 5).toggling(startLine: 5).folded.isEmpty)
        #expect(model.toggling(startLine: 6) == model)
    }

    @Test("unfolding an outer fold leaves the inner folds folded")
    func unfoldOuterKeepsInnerFolded() {
        let model = LeoFoldModel(ranges: [Self.range(2, 30), Self.range(5, 20), Self.range(8, 12)]).foldingAll()
        let opened = model.toggling(startLine: 2)
        #expect(opened.folded == [5, 8])
        #expect(opened.projection().hiddenRanges.map(\.lines) == [6..<21])
        #expect(opened.toggling(startLine: 5).projection().hiddenRanges.map(\.lines) == [9..<13])
    }

    @Test("fold all projects the outermost folds only, as inline ranges")
    func foldAllProjectsOutermostOnly() {
        let model = LeoFoldModel(ranges: [
            Self.range(2, 10), Self.range(4, 8), Self.range(14, 20, hidesClosing: false), Self.range(15, 18)
        ]).foldingAll()
        #expect(model.folded == [2, 4, 14, 15])
        let hidden = model.projection().hiddenRanges
        #expect(hidden.map(\.lines) == [3..<11, 15..<20])
        #expect(hidden.allSatisfy { $0.presentation == .inline })
        #expect(model.unfoldingAll().projection().isIdentity)
        #expect(model.unfoldingAll().ranges == model.ranges)
    }

    @Test("the placeholder counts body lines: 1 line, 2 lines")
    func labelSingularPlural() {
        let model = LeoFoldModel(ranges: [Self.range(2, 4), Self.range(10, 13), Self.range(20, 22, hidesClosing: false)])
            .foldingAll()
        #expect(model.projection().hiddenRanges.map(\.placeholder) == ["··· 1 line", "··· 2 lines", "··· 1 line"])
        let custom = LeoFoldLabels { "\($0)!" }
        #expect(model.projection(labels: custom).hiddenRanges.map(\.placeholder) == ["1!", "2!", "1!"])
    }

    @Test("ranges are sorted, one per header (the outermost), and unfoldable ones are dropped")
    func rangesAreNormalised() {
        let model = LeoFoldModel(ranges: [
            Self.range(9, 12), Self.range(3, 5), Self.range(3, 8), Self.range(20, 21), Self.range(-1, 4)
        ])
        #expect(model.ranges == [Self.range(3, 8), Self.range(9, 12)])
    }

    // MARK: - Edits

    @Test("lines inserted above move ranges and folds with their text")
    func editAboveShiftsFolds() {
        let model = LeoFoldModel(ranges: [Self.range(10, 14), Self.range(20, 25)]).toggling(startLine: 20)
        let inserted = Self.applying(model, replacing: Self.start(3)..<Self.start(3), with: "a\nb\n")
        #expect(inserted.ranges == [Self.range(12, 16), Self.range(22, 27)])
        #expect(inserted.folded == [22])
        let removed = Self.applying(model, replacing: Self.start(3)..<Self.start(5), with: "")
        #expect(removed.ranges == [Self.range(8, 12), Self.range(18, 23)])
        #expect(removed.folded == [18])
    }

    @Test("lines added inside a range grow it, typing on its header changes nothing")
    func editInsideGrowsRange() {
        let model = LeoFoldModel(ranges: [Self.range(10, 14)]).toggling(startLine: 10)
        let grown = Self.applying(model, replacing: Self.start(12)..<Self.start(12), with: "x\ny\n")
        #expect(grown.ranges == [Self.range(10, 16)])
        #expect(grown.folded == [10])
        let typed = Self.applying(model, replacing: Self.end(10)..<Self.end(10), with: "abc")
        #expect(typed == model)
        let enter = Self.applying(model, replacing: Self.end(10)..<Self.end(10), with: "\n")
        #expect(enter.ranges == [Self.range(10, 15)])
        #expect(enter.folded == [10])
    }

    @Test("a whole line pasted in front of the header moves the header down with its text")
    func wholeLinePastedAtHeaderStart() {
        let model = LeoFoldModel(ranges: [Self.range(10, 14)]).toggling(startLine: 10)
        let pasted = Self.applying(model, replacing: Self.start(10)..<Self.start(10), with: "new\n")
        #expect(pasted.ranges == [Self.range(11, 15)])
        #expect(pasted.folded == [11])
    }

    @Test("deleting or joining the header drops its fold and range")
    func deletingHeaderDropsFold() {
        let model = LeoFoldModel(ranges: [Self.range(10, 14), Self.range(20, 25)]).foldingAll()
        let deleted = Self.applying(model, replacing: Self.start(10)..<Self.start(11), with: "")
        #expect(deleted.ranges == [Self.range(19, 24)])
        #expect(deleted.folded == [19])
        let joined = Self.applying(model, replacing: Self.end(20)..<Self.start(21), with: "")
        #expect(joined.ranges == [Self.range(10, 14)])
        #expect(joined.folded == [10])
        let merged = Self.applying(model, replacing: Self.end(9)..<Self.start(10), with: "")
        #expect(merged.ranges == [Self.range(19, 24)])
        #expect(merged.folded == [19])
    }

    @Test("deleting the closing line, or collapsing the body away, drops the range")
    func deletingClosingLineDropsRange() {
        let model = LeoFoldModel(ranges: [Self.range(10, 14)]).foldingAll()
        let closing = Self.applying(model, replacing: Self.start(14)..<Self.start(15), with: "")
        #expect(closing.ranges.isEmpty)
        #expect(closing.folded.isEmpty)
        let body = Self.applying(model, replacing: Self.start(11)..<Self.start(14), with: "")
        #expect(body.ranges.isEmpty)
        #expect(body.folded.isEmpty)
    }

    // MARK: - Reparse

    @Test("a fold survives a reparse when a range still starts on its header")
    func reparseKeepsFoldOnSameHeader() {
        let model = LeoFoldModel(ranges: [Self.range(10, 14)]).toggling(startLine: 10)
        let reparsed = model.reconciled(with: [Self.range(10, 16, hidesClosing: false)])
        #expect(reparsed.ranges == [Self.range(10, 16, hidesClosing: false)])
        #expect(reparsed.folded == [10])
    }

    @Test("a fold goes when the reparse has no range on its header, and new ranges start unfolded")
    func reparseDropsVanishedFold() {
        let model = LeoFoldModel(ranges: [Self.range(10, 14), Self.range(20, 25)]).foldingAll()
        let reparsed = model.reconciled(with: [Self.range(20, 25), Self.range(30, 35)])
        #expect(reparsed.folded == [20])
        #expect(reparsed.ranges.map(\.startLine) == [20, 30])
    }
}
