import Foundation
import Testing

@testable import LeoKit

/// The fast path of `LeoFoldModel.applying` and `LeoTextProjection.applying` (an edit that keeps every line's
/// number changes nothing) against the full mapping, over seeded random documents and edit batches. The
/// fold controller also skips its reconcile for such an edit, which is sound only if the reconcile's input
/// (`foldedRangesNotHidden(by:)`) is unchanged by it: checked here too.
struct LeoFoldModelFastPathTests {
    private struct SplitMix: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }

    /// A document of nested blocks: its text as UTF-16 units, every block's range, and which are folded.
    private struct Document {
        var units: [UInt16] = []
        var ranges: [LeoFoldRange] = []
        var lineCount = 0
        var headers: [Int] = []
        var closings: [Int] = []
    }

    private static func makeDocument(_ rng: inout SplitMix) -> Document {
        var document = Document()
        var lines: [String] = []
        func addBlock(depth: Int) {
            let start = lines.count
            lines.append(String(repeating: " ", count: depth * 2) + "func f\(start)() {")
            for _ in 0..<Int.random(in: 1...3, using: &rng) {
                if depth < 3, Int.random(in: 0..<3, using: &rng) == 0 {
                    addBlock(depth: depth + 1)
                } else {
                    lines.append(String(repeating: " ", count: depth * 2 + 2) + "x = \(lines.count)")
                }
            }
            let closing = Int.random(in: 0..<4, using: &rng) == 0 ? "} else {" : "}"
            lines.append(String(repeating: " ", count: depth * 2) + closing)
            if let range = LeoFoldRange.make(startLine: start, endLine: lines.count - 1, closingLineText: closing) {
                document.ranges.append(range)
                document.headers.append(start)
                document.closings.append(lines.count - 1)
            }
        }
        for _ in 0..<Int.random(in: 8...40, using: &rng) {
            addBlock(depth: 0)
            if Int.random(in: 0..<3, using: &rng) == 0 { lines.append("") }
        }
        let terminators = ["\n", "\r\n"]
        let mixed = Int.random(in: 0..<3, using: &rng)
        let text = lines.enumerated().map { index, line in
            line + (index == lines.count - 1 ? "" : terminators[mixed == 0 ? 0 : mixed == 1 ? 1 : Int.random(in: 0..<2, using: &rng)])
        }.joined()
        document.units = Array(text.utf16)
        document.lineCount = lines.count
        return document
    }

    /// One edit of a random kind, in the text `units` (indexed by `index`).
    private static func makeEdit(_ rng: inout SplitMix, units: [UInt16], index: LeoLineIndex, document: Document) -> LeoLineEdit {
        func anyLine() -> Int { Int.random(in: 0..<index.lineCount, using: &rng) }
        func line(_ candidates: [Int]) -> Int { candidates.isEmpty ? anyLine() : min(candidates.randomElement(using: &rng)!, index.lineCount - 1) }
        /// The offset of the line's text end (before its terminator).
        func textEnd(_ line: Int) -> Int {
            let r = index.range(ofLine: line)!
            var end = r.upperBound
            if end > r.lowerBound, units[end - 1] == 0x0A {
                end -= 1
                if end > r.lowerBound, units[end - 1] == 0x0D { end -= 1 }
            }
            return end
        }
        let inserted = ["x", "yz", "\n", "\r\n", "a\nb\n", "\r", "}", ""].randomElement(using: &rng)!
        switch Int.random(in: 0..<10, using: &rng) {
        case 0:  // same-line insert anywhere
            let l = anyLine(); let r = index.range(ofLine: l)!
            let at = Int.random(in: r.lowerBound...textEnd(l), using: &rng)
            return LeoLineEdit(range: at..<at, replacement: ["x", "yz", "}", "\r"].randomElement(using: &rng)!)
        case 1:  // same-line delete of a few characters
            let l = anyLine(); let lower = index.range(ofLine: l)!.lowerBound; let upper = textEnd(l)
            guard upper > lower else { return LeoLineEdit(range: lower..<lower, replacement: "x") }
            let a = Int.random(in: lower..<upper, using: &rng)
            return LeoLineEdit(range: a..<min(a + Int.random(in: 1...3, using: &rng), upper), replacement: "")
        case 2:  // a header's first and last column
            let l = line(document.headers); let r = index.range(ofLine: l)!
            let at = Bool.random(using: &rng) ? r.lowerBound : textEnd(l)
            return LeoLineEdit(range: at..<at, replacement: inserted)
        case 3:  // a closing line, and its delete at column 0
            let l = line(document.closings); let r = index.range(ofLine: l)!
            if Bool.random(using: &rng), textEnd(l) > r.lowerBound { return LeoLineEdit(range: r.lowerBound..<(r.lowerBound + 1), replacement: "") }
            let at = Bool.random(using: &rng) ? r.lowerBound : textEnd(l)
            return LeoLineEdit(range: at..<at, replacement: inserted)
        case 4:  // column 0 of the line after a closing line
            let l = min(line(document.closings) + 1, index.lineCount - 1); let r = index.range(ofLine: l)!
            if Bool.random(using: &rng), textEnd(l) > r.lowerBound { return LeoLineEdit(range: r.lowerBound..<(r.lowerBound + 1), replacement: "") }
            return LeoLineEdit(range: r.lowerBound..<r.lowerBound, replacement: inserted)
        case 5:  // joins: delete a terminator, alone or with neighbours
            let l = Int.random(in: 0..<max(index.lineCount - 1, 1), using: &rng)
            let r = index.range(ofLine: l)!
            let from = max(r.upperBound - 2, r.lowerBound) + (Bool.random(using: &rng) ? 1 : 0)
            let to = min(r.upperBound + (Bool.random(using: &rng) ? 1 : 0), units.count)
            return LeoLineEdit(range: min(from, to)..<to, replacement: "")
        case 6:  // adds: a break at the start, end or inside of a random line
            let l = anyLine(); let r = index.range(ofLine: l)!
            let at = [r.lowerBound, textEnd(l), Int.random(in: r.lowerBound...textEnd(l), using: &rng)].randomElement(using: &rng)!
            return LeoLineEdit(range: at..<at, replacement: ["\n", "\r\n", "a\nb\n", "\nq"].randomElement(using: &rng)!)
        case 7:  // CRLF pieces: the lone CR, the lone LF, or between them
            guard let crlf = (0..<max(units.count - 1, 0)).filter({ units[$0] == 0x0D && units[$0 + 1] == 0x0A }).randomElement(using: &rng) else {
                return LeoLineEdit(range: 0..<0, replacement: "\r")
            }
            return [
                LeoLineEdit(range: crlf..<(crlf + 1), replacement: ""),
                LeoLineEdit(range: (crlf + 1)..<(crlf + 2), replacement: ""),
                LeoLineEdit(range: (crlf + 1)..<(crlf + 1), replacement: "x"),
                LeoLineEdit(range: crlf..<crlf, replacement: "\r"),
            ].randomElement(using: &rng)!
        case 8:  // a multi-line replacement
            let a = Int.random(in: 0...units.count, using: &rng)
            let b = min(a + Int.random(in: 0...60, using: &rng), units.count)
            return LeoLineEdit(range: a..<b, replacement: inserted)
        default:  // a whole line removed, or its text replaced
            let l = anyLine(); let r = index.range(ofLine: l)!
            return LeoLineEdit(range: r.lowerBound..<r.upperBound, replacement: Bool.random(using: &rng) ? "" : "new line\n")
        }
    }

    private static let seeds = 160
    private static let editsPerDocument = 30

    @Test("the fast path of LeoFoldModel.applying equals the full mapping, edit by edit")
    func foldModelFastPathEqualsFull() {
        var inert = 0
        var moving = 0
        var folds = 0
        for seed in 0..<Self.seeds {
            var rng = SplitMix(state: UInt64(seed) &* 7919 &+ 1)
            let document = Self.makeDocument(&rng)
            let folded = Set(document.ranges.map(\.startLine).filter { _ in Int.random(in: 0..<10, using: &rng) < 6 })
            var fast = LeoFoldModel(ranges: document.ranges, folded: folded)
            var full = fast
            var units = document.units
            folds += fast.folded.count
            for _ in 0..<Self.editsPerDocument {
                let index = LeoLineIndex(String(decoding: units, as: UTF16.self))
                let edit = Self.makeEdit(&rng, units: units, index: index, document: document)
                let isInert = LeoLineShift(edit, in: index).keepsLineNumbers
                fast = fast.applying(edit, in: index)
                full = full.appliedInFull(edit, in: index)
                #expect(fast == full, "seed \(seed): \(edit) (inert: \(isInert))")
                if isInert { inert += 1 } else { moving += 1 }
                units.replaceSubrange(edit.range, with: Array(edit.replacement.utf16))
            }
        }
        #expect(folds > 500 && inert > 1_000 && moving > 1_000, "the run covers folds (\(folds)), inert (\(inert)) and moving (\(moving)) edits")
    }

    @Test("the fast path of LeoTextProjection.applying equals the full mapping, edit by edit")
    func projectionFastPathEqualsFull() {
        for seed in 0..<Self.seeds {
            var rng = SplitMix(state: UInt64(seed) &* 104_729 &+ 3)
            let document = Self.makeDocument(&rng)
            let folded = Set(document.ranges.map(\.startLine).filter { _ in Int.random(in: 0..<10, using: &rng) < 6 })
            let model = LeoFoldModel(ranges: document.ranges, folded: folded)
            // Inline ranges from the model, plus row ranges and gaps the diff views carry.
            var elements: [LeoTextProjection.Element] = model.projection().hiddenRanges.map {
                .hidden(lines: $0.lines, placeholder: $0.placeholder, presentation: $0.presentation)
            }
            for _ in 0..<3 {
                let a = Int.random(in: 0..<max(document.lineCount, 1), using: &rng)
                elements.append(.hidden(lines: a..<(a + 2), placeholder: "row", presentation: .row))
            }
            elements.append(.gap(beforeLine: Int.random(in: 0..<max(document.lineCount, 1), using: &rng), height: 20, id: "g"))
            var fast = LeoTextProjection(elements)
            var full = fast
            var units = document.units
            for _ in 0..<Self.editsPerDocument {
                let index = LeoLineIndex(String(decoding: units, as: UTF16.self))
                let edit = Self.makeEdit(&rng, units: units, index: index, document: document)
                fast = fast.applying(edit, in: index)
                full = full.appliedInFull(edit, in: index)
                #expect(fast == full, "seed \(seed): \(edit)")
                units.replaceSubrange(edit.range, with: Array(edit.replacement.utf16))
            }
        }
    }

    @Test("an edit that keeps line numbers leaves the reconcile input as it was")
    func reconcileInputUnchangedByInertEdits() {
        var checked = 0
        var withWork = 0
        for seed in 0..<Self.seeds {
            var rng = SplitMix(state: UInt64(seed) &* 15_485_863 &+ 5)
            let document = Self.makeDocument(&rng)
            let folded = Set(document.ranges.map(\.startLine).filter { _ in Int.random(in: 0..<10, using: &rng) < 6 })
            var model = LeoFoldModel(ranges: document.ranges, folded: folded)
            // The view shows most of the folds: the rest were dropped by it, so the reconcile has work to find.
            var shown = LeoFoldModel(ranges: document.ranges, folded: folded.filter { _ in Int.random(in: 0..<10, using: &rng) < 8 }).projection()
            var units = document.units
            for _ in 0..<Self.editsPerDocument {
                let index = LeoLineIndex(String(decoding: units, as: UTF16.self))
                let edit = Self.makeEdit(&rng, units: units, index: index, document: document)
                let before = model.foldedRangesNotHidden(by: shown)
                if !before.isEmpty { withWork += 1 }
                let isInert = LeoLineShift(edit, in: index).keepsLineNumbers
                // The full mapping on both: what the view and the fold model really do, with no fast path to agree with itself.
                model = model.appliedInFull(edit, in: index)
                shown = shown.appliedInFull(edit, in: index)
                if isInert {
                    #expect(model.foldedRangesNotHidden(by: shown) == before, "seed \(seed): \(edit)")
                    checked += 1
                }
                units.replaceSubrange(edit.range, with: Array(edit.replacement.utf16))
            }
        }
        #expect(checked > 1_000 && withWork > 1_000, "inert checks \(checked), steps where the reconcile finds work \(withWork)")
    }
}

struct LeoProjectionRemovingManyTests {
    @Test("removing the hidden ranges touching several line spans at once equals removing them one by one")
    func removingManyEqualsOneByOne() {
        var generator = SystemRandomNumberGenerator()
        for _ in 0..<300 {
            var line = 0
            var elements: [LeoTextProjection.Element] = []
            for _ in 0..<Int.random(in: 0...40, using: &generator) {
                line += Int.random(in: 2...5, using: &generator)
                let length = Int.random(in: 1...4, using: &generator)
                elements.append(.hidden(lines: line..<(line + length), placeholder: "p", presentation: .inline))
                line += length
            }
            let projection = LeoTextProjection(elements)
            let spans = (0..<Int.random(in: 0...12, using: &generator)).map { _ -> ClosedRange<Int> in
                let a = Int.random(in: 0...(line + 3), using: &generator)
                return a...(a + Int.random(in: 0...6, using: &generator))
            }
            let oneByOne = spans.reduce(projection) { $0.removingHidden(intersecting: $1) }
            #expect(projection.removingHidden(intersectingAny: spans) == oneByOne)
        }
    }
}
