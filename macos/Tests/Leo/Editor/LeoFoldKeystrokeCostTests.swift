import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// What one keystroke at hundreds of carets costs the folds, counted (no clock), with every block folded
/// (`LeoFoldTestRig.blocks`: block `n`'s header is line `5n`, its body lines `5n + 1 … 5n + 3`).
/// The timed budgets are in `LeoEngineM2PerfTests`.
@MainActor
struct LeoFoldKeystrokeCostTests {
    private static let blockCount = 400
    private static let caretCount = 200

    private func foldedRig() async -> LeoFoldTestRig {
        let blocks = LeoFoldTestRig.blocks(Self.blockCount)
        let rig = LeoFoldTestRig(text: blocks.text, ranges: blocks.ranges)
        rig.textView.isMultiCursorEnabled = true
        await rig.controller.foldAll()
        rig.view.layOut()
        return rig
    }

    private func type(_ text: String, atColumn column: Int, ofLines lines: [Int], in rig: LeoFoldTestRig) throws {
        let controller = try #require(rig.textView.multiCursor)
        controller.setSelection(LeoMultiSelection(lines.map { LeoCaret(rig.start(ofLine: $0) + column) }))
        rig.textView.insertText(text, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    // MARK: - Carets on visible lines (the header rows)

    @Test func aKeystrokeAtCaretsOnHeaderRowsScansTheFoldsOnceAndShowsNothing() async throws {
        let rig = await foldedRig()
        defer { rig.close() }
        let scans = rig.controller.reconcileScans
        let shows = rig.stack.projectionShows

        try type("x", atColumn: 2, ofLines: (0..<Self.caretCount).map { 5 * $0 }, in: rig)

        #expect(rig.controller.reconcileScans - scans <= 1, "one scan for \(Self.caretCount) edits, not one per caret")
        #expect(rig.stack.projectionShows == shows, "typing within header lines changes no projection")
        #expect(rig.hiddenLines.count == Self.blockCount, "every fold is still folded")
        #expect(rig.text(ofLine: 0) == "fuxnc f0() {" && rig.text(ofLine: 5 * (Self.caretCount - 1)) == "fuxnc f199() {")
    }

    // MARK: - Carets inside folds (reached by a word move, or a fold made around them)

    private static let foldsHoldingCarets = 50

    @Test func aKeystrokeAtCaretsInsideFoldsOpensThemTogetherInOneShow() async throws {
        let rig = await foldedRig()
        defer { rig.close() }
        let bodyLines = (0..<Self.foldsHoldingCarets).map { 5 * $0 + 1 }
        let shows = rig.stack.projectionShows

        try type("x", atColumn: 6, ofLines: bodyLines, in: rig)

        #expect(rig.stack.projectionShows - shows == 1, "the folds open in one show")
        #expect(rig.hiddenLines.count == Self.blockCount - Self.foldsHoldingCarets, "only the folds holding a caret opened")
        for line in bodyLines {
            #expect(rig.text(ofLine: line).hasPrefix("    lext a"), "line \(line) took its character")
            #expect(rig.stack.projection.role(ofLine: line) == .visible, "the character landed in a line that is shown")
        }
        #expect((0..<Self.foldsHoldingCarets).allSatisfy { !rig.isFolded(5 * $0) } && rig.isFolded(5 * Self.foldsHoldingCarets))
    }

    @Test func foldsAreRevealedBeforeTheTextChanges() async throws {
        let rig = await foldedRig()
        defer { rig.close() }
        let before = rig.buffer.text
        var textAtReveal: [String] = []
        let original = rig.stack.onRevealHiddenBatch
        rig.stack.onRevealHiddenBatch = { requests in
            textAtReveal.append(rig.buffer.text)
            original?(requests)
        }
        let originalSingle = rig.stack.onRevealHidden
        rig.stack.onRevealHidden = { request in
            textAtReveal.append(rig.buffer.text)
            originalSingle?(request)
        }

        try type("x", atColumn: 6, ofLines: [1, 6, 11], in: rig)

        #expect(!textAtReveal.isEmpty && textAtReveal.allSatisfy { $0 == before }, "every reveal ran before the keystroke's text landed")
        #expect(rig.buffer.text != before)
    }
}
