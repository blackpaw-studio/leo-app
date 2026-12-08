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
        for closing in ["} else {", "end", "}) { x }", "},,"] {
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

    @Test("an indentation block (empty closing text) hides its last line too and counts it")
    func indentationBlockHidesEveryBodyLine() throws {
        for closing in ["", "  ", "\t"] {
            let two = try #require(LeoFoldRange.make(startLine: 12, endLine: 14, closingLineText: closing))
            #expect(two.hidesClosingLine)
            #expect(two.hiddenLines == 13..<15)
            #expect(two.bodyLineCount == 2)
        }
    }

    @Test("a one-line indentation body folds, and its placeholder reads 1 line")
    func oneLineIndentationBodyFolds() throws {
        let one = try #require(LeoFoldRange.make(startLine: 12, endLine: 13, closingLineText: ""))
        #expect(one.hiddenLines == 13..<14)
        #expect(one.bodyLineCount == 1)
        #expect(LeoFoldRange.make(startLine: 12, endLine: 12, closingLineText: "") == nil)
        let model = LeoFoldModel(ranges: [one, try #require(LeoFoldRange.make(startLine: 20, endLine: 22, closingLineText: ""))])
            .foldingAll()
        let hidden = model.projection().hiddenRanges
        #expect(hidden.map(\.lines) == [13..<14, 21..<23])
        #expect(hidden.map(\.placeholder) == ["··· 1 line", "··· 2 lines"])
    }

    @Test("braces are unchanged: } hides, the count is body lines only, a two-line block cannot fold")
    func braceBlocksUnchanged() throws {
        let block = try #require(LeoFoldRange.make(startLine: 12, endLine: 14, closingLineText: "}"))
        #expect(block.hiddenLines == 13..<15)
        #expect(block.bodyLineCount == 1)
        let big = try #require(LeoFoldRange.make(startLine: 12, endLine: 20, closingLineText: "})"))
        #expect(big.hiddenLines == 13..<21)
        #expect(big.bodyLineCount == 7)
        #expect(LeoFoldRange.make(startLine: 12, endLine: 13, closingLineText: "}") == nil)
        let model = LeoFoldModel(ranges: [block]).foldingAll()
        #expect(model.projection().hiddenRanges.map(\.placeholder) == ["··· 1 line"])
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
        let model = LeoFoldModel(ranges: [Self.range(10, 14)])
        let closing = Self.applying(model, replacing: Self.start(14)..<Self.start(15), with: "")
        #expect(closing.ranges.isEmpty)
        #expect(closing.folded.isEmpty)
        let body = Self.applying(model.foldingAll(), replacing: Self.start(11)..<Self.start(14), with: "")
        #expect(body.ranges.isEmpty)
        #expect(body.folded.isEmpty)
    }

    @Test("Return at the end of a folded header unfolds it; the range stays")
    func returnAtHeaderEndDropsFold() {
        let model = LeoFoldModel(ranges: [Self.range(10, 14)]).foldingAll()
        let enter = Self.applying(model, replacing: Self.end(10)..<Self.end(10), with: "\n")
        #expect(enter.folded.isEmpty)
        #expect(enter.ranges == [Self.range(10, 15)])
        // The same for a Return that also types indentation.
        let indented = Self.applying(model, replacing: Self.end(10)..<Self.end(10), with: "\n  ")
        #expect(indented.folded.isEmpty)
    }

    @Test("Return inside a folded header keeps the fold on the split-off tail")
    func returnInsideHeaderKeepsFoldOnTail() {
        let model = LeoFoldModel(ranges: [Self.range(10, 14)]).foldingAll()
        let split = Self.applying(model, replacing: (Self.start(10) + 1)..<(Self.start(10) + 1), with: "\n")
        #expect(split.ranges == [Self.range(11, 15)])
        #expect(split.folded == [11])
    }

    /// Not covered: an edit that leaves a fold only its closing line. The model
    /// drops that bodiless range, the projection would keep a lone `}` hidden;
    /// the view reveals a fold before any edit that touches it, so it never lands.
    @Test("the model and its projection agree on hidden lines after every edit")
    func modelAndProjectionAgree() {
        let model = LeoFoldModel(ranges: [Self.range(10, 14), Self.range(20, 25, hidesClosing: false), Self.range(30, 36)])
            .foldingAll()
        let index = LeoLineIndex(Self.text)
        let edits: [(String, LeoLineEdit)] = [
            ("return at header end", .init(range: Self.end(10)..<Self.end(10), replacement: "\n")),
            ("return with indent", .init(range: Self.end(10)..<Self.end(10), replacement: "\n  ")),
            ("return in header", .init(range: (Self.start(10) + 1)..<(Self.start(10) + 1), replacement: "\n")),
            ("two returns in header", .init(range: (Self.start(10) + 1)..<(Self.start(10) + 1), replacement: "\n\n")),
            ("return replacing header tail", .init(range: (Self.start(10) + 1)..<Self.end(10), replacement: "\n")),
            ("typing at header end", .init(range: Self.end(10)..<Self.end(10), replacement: "abc")),
            ("deleting header", .init(range: Self.start(10)..<Self.start(11), replacement: "")),
            ("joining header to body", .init(range: Self.end(10)..<Self.start(11), replacement: "")),
            ("merging header into line above", .init(range: Self.end(9)..<Self.start(10), replacement: "")),
            ("inserting above", .init(range: Self.start(3)..<Self.start(3), replacement: "a\nb\n")),
            ("deleting above", .init(range: Self.start(3)..<Self.start(5), replacement: "")),
            ("whole line at header start", .init(range: Self.start(10)..<Self.start(10), replacement: "new\n")),
            ("whole line at body start", .init(range: Self.start(11)..<Self.start(11), replacement: "new\n")),
            ("whole line inside body", .init(range: Self.start(12)..<Self.start(12), replacement: "new\n")),
            ("deleting part of the body", .init(range: Self.start(12)..<Self.start(13), replacement: "")),
            ("deleting closing line", .init(range: Self.start(14)..<Self.start(15), replacement: "")),
            ("whole line after the fold", .init(range: Self.start(15)..<Self.start(15), replacement: "new\n")),
            ("return at unhidden-closing fold header", .init(range: Self.end(20)..<Self.end(20), replacement: "\n"))
        ]
        for (name, edit) in edits {
            let viaModel = model.applying(edit, in: index).projection()
            let viaProjection = model.projection().applying(edit, in: index)
            #expect(viaModel.hiddenRanges.map(\.lines) == viaProjection.hiddenRanges.map(\.lines), "\(name)")
        }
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
