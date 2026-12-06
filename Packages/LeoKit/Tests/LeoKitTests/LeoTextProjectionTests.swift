import CoreGraphics
import Foundation
import Testing

@testable import LeoKit

/// The display projection: storage lines mapped to display rows (hidden
/// ranges collapse to one placeholder row, gaps add height but no rows), and
/// elements that stay on their text across edits that add or remove lines.
struct LeoTextProjectionTests {
    /// "L0\nL1\n…" with `count` lines and no trailing newline.
    private static func numbered(_ count: Int) -> String {
        (0..<count).map { "L\($0)" }.joined(separator: "\n")
    }

    /// The first UTF-16 offset of `line` in `text`.
    private static func start(_ line: Int, in text: String) -> Int {
        LeoLineIndex(text).range(ofLine: line)!.lowerBound
    }

    /// `projection` after replacing `range` (UTF-16) of `text` with `replacement`.
    private static func edit(
        _ projection: LeoTextProjection, in text: String, replacing range: Range<Int>, with replacement: String
    ) -> LeoTextProjection {
        projection.applying(LeoLineEdit(range: range, replacement: replacement), in: LeoLineIndex(text))
    }

    private static let text = numbered(30)
    private static let sample = LeoTextProjection([
        .hidden(lines: 10..<20, placeholder: "10 lines"),
        .gap(beforeLine: 5, height: 40, id: "header"),
    ])

    // MARK: - Row mapping

    @Test("the identity maps every line to its own row")
    func identity() {
        let projection = LeoTextProjection.identity
        #expect(projection.isIdentity)
        for line in [0, 1, 7, 500] {
            #expect(projection.displayRow(forLine: line) == line)
            #expect(projection.line(forDisplayRow: line) == line)
            #expect(projection.role(ofLine: line) == .visible)
        }
        #expect(projection.line(forDisplayRow: -1) == nil)
    }

    @Test("a hidden range is one placeholder row on its first line")
    func hiddenRowMapping() {
        let projection = LeoTextProjection([
            .hidden(lines: 10..<12, placeholder: "b"),
            .hidden(lines: 3..<6, placeholder: "a"),
        ])
        let rows = (0...13).map(projection.displayRow(forLine:))
        #expect(rows == [0, 1, 2, 3, 3, 3, 4, 5, 6, 7, 8, 8, 9, 10])
        #expect([0, 1, 2, 3, 4, 7, 8, 9].map(projection.line(forDisplayRow:)) == [0, 1, 2, 3, 6, 9, 10, 12])
        #expect(projection.line(forDisplayRow: -3) == nil)

        let first = LeoTextProjection.HiddenRange(lines: 3..<6, placeholder: "a")
        #expect(projection.role(ofLine: 3) == .placeholder(first))
        #expect(projection.role(ofLine: 4) == .hidden(first))
        #expect(projection.role(ofLine: 5) == .hidden(first))
        #expect(projection.role(ofLine: 6) == .visible)
    }

    @Test("a row maps back to the line it shows, for every line")
    func rowsRoundTrip() {
        let projection = LeoTextProjection([
            .hidden(lines: 0..<4, placeholder: "top"),
            .hidden(lines: 4..<5, placeholder: "adjacent"),
            .hidden(lines: 9..<15, placeholder: "middle"),
        ])
        for line in 0..<20 {
            let shown = projection.line(forDisplayRow: projection.displayRow(forLine: line))
            switch projection.role(ofLine: line) {
            case .visible: #expect(shown == line)
            case .placeholder(let range), .hidden(let range): #expect(shown == range.lines.lowerBound)
            }
        }
    }

    @Test("an overlapping hidden range loses to the outer one; empty ones are dropped")
    func overlappingHiddenOutermostWins() {
        let projection = LeoTextProjection([
            .hidden(lines: 5..<8, placeholder: "inner"),
            .hidden(lines: 2..<10, placeholder: "outer"),
            .hidden(lines: 9..<14, placeholder: "straddles"),
            .hidden(lines: 20..<20, placeholder: "empty"),
        ])
        #expect(projection.hiddenRanges == [LeoTextProjection.HiddenRange(lines: 2..<10, placeholder: "outer")])
    }

    // MARK: - Gaps

    @Test("gaps add height, not rows, and several before one line sum")
    func gapsSum() {
        let projection = LeoTextProjection([
            .gap(beforeLine: 4, height: 20, id: "header"),
            .gap(beforeLine: 0, height: 12, id: "top"),
            .gap(beforeLine: 4, height: 30, id: "comment"),
        ])
        #expect(projection.gapHeight(beforeLine: 4) == 50)
        #expect(projection.gapHeight(beforeLine: 0) == 12)
        #expect(projection.gapHeight(beforeLine: 3) == 0)
        #expect(projection.gaps(beforeLine: 4).map(\.id) == ["header", "comment"])
        #expect(projection.gaps(in: 0..<5).map(\.id) == ["top", "header", "comment"])
        #expect(projection.displayRow(forLine: 7) == 7)
        #expect(!projection.isIdentity)
    }

    @Test("a negative gap height counts as none and a negative line is dropped")
    func gapValidation() {
        let projection = LeoTextProjection([
            .gap(beforeLine: 2, height: -5, id: "a"),
            .gap(beforeLine: -1, height: 10, id: "b"),
        ])
        #expect(projection.gapHeight(beforeLine: 2) == 0)
        #expect(projection.gaps.map(\.id) == ["a"])
    }

    // MARK: - Anchoring across edits

    @Test("lines inserted above move every element down with its text")
    func insertAboveShifts() {
        let text = Self.text
        let moved = Self.edit(Self.sample, in: text, replacing: Self.start(1, in: text)..<Self.start(1, in: text), with: "x\ny\n")
        #expect(moved == LeoTextProjection([
            .hidden(lines: 12..<22, placeholder: "10 lines"),
            .gap(beforeLine: 7, height: 40, id: "header"),
        ]))
    }

    @Test("lines deleted above move every element up with its text")
    func deleteAboveShifts() {
        let text = Self.text
        let moved = Self.edit(Self.sample, in: text, replacing: Self.start(1, in: text)..<Self.start(4, in: text), with: "")
        #expect(moved == LeoTextProjection([
            .hidden(lines: 7..<17, placeholder: "10 lines"),
            .gap(beforeLine: 2, height: 40, id: "header"),
        ]))
    }

    @Test("edits below the elements leave them alone")
    func editBelowKeeps() {
        let text = Self.text
        let moved = Self.edit(Self.sample, in: text, replacing: Self.start(22, in: text)..<Self.start(25, in: text), with: "a\nb\nc\nd\n")
        #expect(moved == Self.sample)
    }

    @Test("a line typed inside a hidden range grows it; deleted lines shrink it")
    func editInsideHiddenResizes() {
        let text = Self.text
        let grown = Self.edit(Self.sample, in: text, replacing: Self.start(13, in: text)..<Self.start(13, in: text), with: "new\n")
        #expect(grown.hiddenRanges.map(\.lines) == [10..<21])
        let shrunk = Self.edit(Self.sample, in: text, replacing: Self.start(12, in: text)..<Self.start(15, in: text), with: "")
        #expect(shrunk.hiddenRanges.map(\.lines) == [10..<17])
    }

    @Test("typing at the start of a gap's line keeps the gap above that line")
    func typingOnAGapLineKeepsIt() {
        let text = Self.text
        let typed = Self.edit(Self.sample, in: text, replacing: Self.start(5, in: text)..<Self.start(5, in: text), with: "abc")
        #expect(typed.gaps.map(\.line) == [5])
        // A new line typed at the end of the line above pushes the gap down with "L5".
        let above = Self.start(5, in: text) - 1
        let pushed = Self.edit(Self.sample, in: text, replacing: above..<above, with: "\nnew")
        #expect(pushed.gaps.map(\.line) == [6])
    }

    @Test("a deleted line's gap joins the line its text merged into, and sums there")
    func deletedLinesGapsMergeAndSum() {
        let text = Self.text
        let projection = LeoTextProjection([
            .gap(beforeLine: 3, height: 10, id: "a"),
            .gap(beforeLine: 5, height: 20, id: "b"),
            .gap(beforeLine: 6, height: 30, id: "c"),
        ])
        // Select from the start of line 3 to the start of line 6 and delete.
        let deleted = Self.edit(projection, in: text, replacing: Self.start(3, in: text)..<Self.start(6, in: text), with: "")
        #expect(deleted.gaps.map(\.id) == ["a", "b", "c"])
        #expect(deleted.gapHeight(beforeLine: 3) == 60)
    }

    @Test("an edit from a visible line into a hidden range leaves the merged line visible")
    func editIntoHiddenFromAbove() {
        let text = Self.text
        // From the middle of line 8 (visible) to the middle of line 12 (hidden).
        let from = Self.start(8, in: text) + 1
        let to = Self.start(12, in: text) + 1
        let edited = Self.edit(Self.sample, in: text, replacing: from..<to, with: "")
        // Line 8 now holds visible and hidden text: shown. Old lines 13–19 stay hidden.
        #expect(edited.hiddenRanges.map(\.lines) == [9..<16])
        #expect(edited.role(ofLine: 8) == .visible)
    }

    @Test("an edit from a hidden range out to a visible line leaves the merged line visible")
    func editOutOfHiddenBelow() {
        let text = Self.text
        let from = Self.start(18, in: text) + 1
        let to = Self.start(22, in: text) + 1
        let edited = Self.edit(Self.sample, in: text, replacing: from..<to, with: "")
        #expect(edited.hiddenRanges.map(\.lines) == [10..<18])
        #expect(edited.role(ofLine: 18) == .visible)
    }

    @Test("joining the line above onto a placeholder keeps the joined line visible")
    func joiningOntoPlaceholderKeepsVisible() {
        let text = Self.text
        let newline = Self.start(10, in: text) - 1
        let joined = Self.edit(Self.sample, in: text, replacing: newline..<(newline + 1), with: "")
        #expect(joined.hiddenRanges.map(\.lines) == [10..<19])
        #expect(joined.role(ofLine: 9) == .visible)
    }

    @Test("deleting all of a hidden range's text drops it; so does replacing across it")
    func deletingHiddenTextDropsIt() {
        let text = Self.text
        let removed = Self.edit(Self.sample, in: text, replacing: Self.start(10, in: text)..<Self.start(20, in: text), with: "")
        #expect(removed.hiddenRanges.isEmpty)
        let across = Self.edit(Self.sample, in: text, replacing: (Self.start(8, in: text) + 1)..<(Self.start(22, in: text) + 1), with: "x")
        #expect(across.hiddenRanges.isEmpty)
        #expect(across.gaps.map(\.line) == [5])
    }

    @Test("a newline typed at the start of the first line after a hidden range stays visible")
    func newlineAfterHiddenStaysVisible() {
        let text = Self.text
        let edited = Self.edit(Self.sample, in: text, replacing: Self.start(20, in: text)..<Self.start(20, in: text), with: "\n")
        #expect(edited.hiddenRanges.map(\.lines) == [10..<20])
        #expect(edited.role(ofLine: 20) == .visible)
    }

    @Test("deleting the whole line above a hidden range keeps every hidden line hidden")
    func wholeLineDeleteAboveKeepsHidden() {
        let text = Self.text
        let line9 = Self.start(9, in: text)..<Self.start(10, in: text)
        // Triple-click line 9 and delete it (or cut it): the range moves up with its text.
        let deleted = Self.edit(Self.sample, in: text, replacing: line9, with: "")
        #expect(deleted.hiddenRanges.map(\.lines) == [9..<19])
        // Replaced by whole lines: they stay above the hidden text.
        let replaced = Self.edit(Self.sample, in: text, replacing: line9, with: "a\nb\n")
        #expect(replaced.hiddenRanges.map(\.lines) == [11..<21])
    }

    @Test("an edit touches a hidden range when it changes or joins its text, not when it removes whole lines beside it")
    func hiddenRangesTouchedByEdits() {
        let text = Self.text
        func touched(_ range: Range<Int>, _ replacement: String) -> [Range<Int>] {
            Self.sample.hiddenRanges(touchedBy: LeoLineEdit(range: range, replacement: replacement), in: LeoLineIndex(text)).map(\.lines)
        }
        let line9 = Self.start(9, in: text)
        let line10 = Self.start(10, in: text)
        let line20 = Self.start(20, in: text)
        // Whole lines beside it.
        #expect(touched(line9..<line10, "").isEmpty)
        #expect(touched(line9..<line10, "a\n").isEmpty)
        #expect(touched(line20..<Self.start(21, in: text), "").isEmpty)
        // Its text changed, or joined to a visible line.
        #expect(touched(line10..<line10, "x") == [10..<20])
        #expect(touched(line9..<(line10 + 1), "") == [10..<20])
        #expect(touched((line10 - 1)..<line10, "") == [10..<20])
        #expect(touched((line20 - 1)..<line20, "") == [10..<20])
        #expect(touched(line9..<line10, "a") == [10..<20])
    }

    /// `projection` after each edit in turn, starting from `text`, and the
    /// text each hidden range hides at the end.
    private static func hiddenText(
        _ projection: LeoTextProjection, from text: String, after edits: [(Range<Int>, String)]
    ) -> [String] {
        var projection = projection
        var current = text
        for (range, replacement) in edits {
            let edit = LeoLineEdit(range: range, replacement: replacement)
            projection = projection.applying(edit, in: LeoLineIndex(current))
            current = (current as NSString).replacingCharacters(in: NSRange(location: range.lowerBound, length: range.count), with: replacement)
        }
        let index = LeoLineIndex(current)
        return projection.hiddenRanges.map { hidden in
            let start = index.range(ofLine: hidden.lines.lowerBound)!.lowerBound
            let end = index.range(ofLine: hidden.lines.upperBound - 1)!.upperBound
            return (current as NSString).substring(with: NSRange(location: start, length: end - start))
        }
    }

    /// Undo and redo are edits like any other: whatever they put back is
    /// never hidden, and what stayed hidden stays hidden. (`range.upperBound`
    /// of the last hidden line includes its line break.)
    @Test("undo and redo of a whole-line delete beside a hidden range hide exactly the text they hid before")
    func undoRedoOfWholeLineDeletes() {
        let text = Self.text
        let hidden = Self.hiddenText(Self.sample, from: text, after: [])
        #expect(hidden == [(10..<20).map { "L\($0)\n" }.joined()])
        let line9 = Self.start(9, in: text)
        let line10 = Self.start(10, in: text)
        let line20 = Self.start(20, in: text)
        // The line above: deleted, undone, redone.
        let above = [(line9..<line10, ""), (line9..<line9, "L9\n")]
        #expect(Self.hiddenText(Self.sample, from: text, after: above) == hidden)
        #expect(Self.hiddenText(Self.sample, from: text, after: above + [(line9..<line10, "")]) == hidden)
        // The line below.
        let below = [(line20..<Self.start(21, in: text), ""), (line20..<line20, "L20\n")]
        #expect(Self.hiddenText(Self.sample, from: text, after: below) == hidden)
        // Its first line, deleted in another view: the rest stays hidden,
        // and the undo puts the line back outside it.
        let first = [(line10..<Self.start(11, in: text), ""), (line10..<line10, "L10\n")]
        let rest = [(11..<20).map { "L\($0)\n" }.joined()]
        #expect(Self.hiddenText(Self.sample, from: text, after: Array(first.prefix(1))) == rest)
        #expect(Self.hiddenText(Self.sample, from: text, after: first) == rest)
    }

    @Test("whole lines put at the start of a hidden range's first line stay visible above it")
    func wholeLinesInsertedAtHiddenStartStayVisible() {
        let text = Self.text
        let line10 = Self.start(10, in: text)
        let pasted = Self.edit(Self.sample, in: text, replacing: line10..<line10, with: "a\nb\n")
        #expect(pasted.hiddenRanges.map(\.lines) == [12..<22])
        // Nothing hidden changes, so revealing it isn't needed; inside the range it is.
        #expect(Self.sample.hiddenRanges(touchedBy: LeoLineEdit(range: line10..<line10, replacement: "a\n"), in: LeoLineIndex(text)).isEmpty)
        let inside = Self.start(12, in: text)
        #expect(Self.sample.hiddenRanges(touchedBy: LeoLineEdit(range: inside..<inside, replacement: "a\n"), in: LeoLineIndex(text)).map(\.lines) == [10..<20])
    }

    /// Random edits over random projections: whatever the edit, the result is
    /// a well-formed projection over the new text (sorted, disjoint,
    /// non-empty hidden ranges and gaps on lines that exist), and an edit
    /// confined to visible lines never hides anything.
    @Test("any edit leaves a well-formed projection over the new text")
    func randomEditsStayWellFormed() {
        var random = SeededRandom(seed: 0x5EED)
        for _ in 0..<400 {
            let lineCount = Int.random(in: 1...40, using: &random)
            let text = Self.numbered(lineCount)
            let length = text.utf16.count
            var elements: [LeoTextProjection.Element] = []
            for _ in 0..<Int.random(in: 0...4, using: &random) {
                let lower = Int.random(in: 0..<lineCount, using: &random)
                let upper = Int.random(in: lower...lineCount, using: &random)
                elements.append(.hidden(lines: lower..<upper, placeholder: "h"))
                elements.append(.gap(beforeLine: Int.random(in: 0..<lineCount, using: &random), height: 10, id: "g\(elements.count)"))
            }
            let projection = LeoTextProjection(elements)
            let a = Int.random(in: 0...length, using: &random)
            let b = Int.random(in: a...min(length, a + 30), using: &random)
            let replacement = ["", "x", "\n", "a\nb", "\n\n\n"].randomElement(using: &random)!
            let edited = Self.edit(projection, in: text, replacing: a..<b, with: replacement)

            let newIndex = LeoLineIndex(text).applying(LeoLineEdit(range: a..<b, replacement: replacement))
            var previousEnd = 0
            for range in edited.hiddenRanges {
                #expect(!range.lines.isEmpty)
                #expect(range.lines.lowerBound >= previousEnd)
                #expect(range.lines.upperBound <= newIndex.lineCount)
                previousEnd = range.lines.upperBound
            }
            #expect(edited.gaps.allSatisfy { (0..<newIndex.lineCount).contains($0.line) })
            #expect(edited.gaps.map(\.line) == edited.gaps.map(\.line).sorted())
            #expect(edited.gaps.count == projection.gaps.count)

            // Confined to visible lines: what it leaves behind is visible too.
            let index = LeoLineIndex(text)
            let touched = index.line(at: a)...index.line(at: b)
            if touched.allSatisfy({ projection.role(ofLine: $0) == .visible }) {
                let breaks = replacement.filter { $0 == "\n" }.count
                let left = touched.lowerBound...(touched.lowerBound + breaks)
                #expect(left.allSatisfy { edited.role(ofLine: $0) == .visible })
                #expect(edited.hiddenRanges.map(\.lines.count) == projection.hiddenRanges.map(\.lines.count))
            }
        }
    }

    // MARK: - What a change touches

    @Test("the lines to redisplay are exactly the elements that differ")
    func changedLines() {
        let base = Self.sample
        #expect(base.changedLines(from: base).isEmpty)
        #expect(base.changedLines(from: .identity) == [5..<6, 10..<20])
        let moved = LeoTextProjection([
            .hidden(lines: 10..<20, placeholder: "10 lines"),
            .gap(beforeLine: 5, height: 60, id: "header"),
            .gap(beforeLine: 25, height: 10, id: "comment"),
        ])
        #expect(moved.changedLines(from: base) == [5..<6, 25..<26])
        let relabelled = LeoTextProjection([
            .hidden(lines: 10..<20, placeholder: "Show 10 lines"),
            .gap(beforeLine: 5, height: 40, id: "header"),
        ])
        #expect(relabelled.changedLines(from: base) == [10..<20])
        // Overlapping and adjacent changes coalesce.
        let grown = LeoTextProjection([.hidden(lines: 8..<22, placeholder: "10 lines"), .gap(beforeLine: 5, height: 40, id: "header")])
        #expect(grown.changedLines(from: base) == [8..<22])
    }

    @Test("revealing lines removes every hidden range they touch")
    func removingHidden() {
        let projection = LeoTextProjection([
            .hidden(lines: 2..<5, placeholder: "a"),
            .hidden(lines: 10..<20, placeholder: "b"),
            .gap(beforeLine: 3, height: 10, id: "g"),
        ])
        #expect(projection.removingHidden(intersecting: 4...4).hiddenRanges.map(\.lines) == [10..<20])
        #expect(projection.removingHidden(intersecting: 5...9) == projection)
        #expect(projection.removingHidden(intersecting: 0...30).hiddenRanges.isEmpty)
        #expect(projection.removingHidden(intersecting: 0...30).gaps.count == 1)
    }
}

/// Line styles (diff bands) keep to their text across edits like hidden ranges.
struct LeoTextProjectionLineStylesTests {
    private static let text = (0..<20).map { "L\($0)" }.joined(separator: "\n")

    private static func start(_ line: Int) -> Int {
        LeoLineIndex(text).range(ofLine: line)!.lowerBound
    }

    @Test("a style covers its lines and nothing else; overlaps keep the first")
    func lookup() {
        let styles = LeoLineStyles([(3..<5, .added), (8..<9, .removed), (4..<7, .removed)])
        #expect((0..<10).map(styles.style(ofLine:)) == [nil, nil, nil, .added, .added, nil, nil, nil, .removed, nil])
    }

    @Test("a line typed at the end of an added run is added too")
    func newLineAtEndOfRunExtends() {
        let styles = LeoLineStyles([(3..<5, .added)])
        let end = Self.start(5) - 1
        let edited = styles.applying(LeoLineEdit(range: end..<end, replacement: "\nmore"), in: LeoLineIndex(Self.text))
        #expect(edited.runs.map(\.lines) == [3..<6])
    }

    @Test("lines inserted above move a run down")
    func insertAboveShifts() {
        let styles = LeoLineStyles([(3..<5, .added)])
        let edited = styles.applying(LeoLineEdit(range: 0..<0, replacement: "a\nb\n"), in: LeoLineIndex(Self.text))
        #expect(edited.runs.map(\.lines) == [5..<7])
    }

    @Test("deleting the whole line above a run keeps the run on its lines")
    func wholeLineDeleteAboveKeepsRun() {
        let styles = LeoLineStyles([(3..<5, .added)])
        let edited = styles.applying(LeoLineEdit(range: Self.start(2)..<Self.start(3), replacement: ""), in: LeoLineIndex(Self.text))
        #expect(edited.runs.map(\.lines) == [2..<4])
    }

    @Test("the lines to redisplay are the runs that differ")
    func changedLines() {
        let base = LeoLineStyles([(3..<5, .added)])
        #expect(base.changedLines(from: base).isEmpty)
        #expect(LeoLineStyles([(3..<5, .removed)]).changedLines(from: base) == [3..<5])
        #expect(LeoLineStyles().changedLines(from: base) == [3..<5])
    }
}

/// A deterministic generator (SplitMix64), so a failure reproduces.
private struct SeededRandom: RandomNumberGenerator {
    private var state: UInt64

    init(seed: UInt64) {
        state = seed
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
