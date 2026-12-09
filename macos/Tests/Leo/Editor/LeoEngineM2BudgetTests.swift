import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// The engine M2 budgets that count work instead of time (plan step 9), so they hold on any host:
/// no wall clock, no sizes beyond what the case needs. The timing budgets are in `LeoEngineM2PerfTests`.
@MainActor
struct LeoEngineM2BudgetTests {
    private typealias Rig = LeoProjectionTestRig

    /// A 400 pt window shows ~30 lines and TextKit 2 lays out about a screen beyond it: a keystroke
    /// regenerating more than this many paragraphs in one view is walking the document.
    private static let paragraphsPerView = 150
    /// Why: the same keystroke on an 8× larger buffer may differ by a few paragraphs of layout
    /// rounding, never by a walk.
    private static let sizeSlack = 8

    // MARK: - Shared-buffer Gotcha 1, with the real fold controller

    /// Paragraphs regenerated per view by one keystroke at the top, with two views of a buffer of
    /// about `length` UTF-16 units. A folds everything, opens everything and folds everything again
    /// (the sequence that fills the content storage's paragraph cache), then scrolls back to the top.
    private func keystrokeCost(length: Int) async -> (a: Int, b: Int, edits: (Int, Int)) {
        let blocks = Self.blocks(forLength: length)
        let buffer = LeoEditorBuffer(text: blocks.text)
        let a = LeoFoldTestRig(buffer, ranges: blocks.ranges)
        let b = Rig(buffer)
        defer { a.close(); b.close() }
        a.view.scroll(toY: a.textView.frame.height / 2)
        await a.controller.foldAll()
        a.controller.unfoldAll()
        await a.controller.foldAll()
        a.view.scroll(toY: 0)
        a.view.layOut()
        b.layOut()
        a.stack.decorations.resetVendedParagraphs()
        b.stack.decorations.resetVendedParagraphs()
        let editsBefore = (a.stack.characterEdits, b.stack.characterEdits)

        a.textView.setSelectedRange(NSRange(location: a.start(ofLine: 0) + 2, length: 0))
        a.textView.insertText("x", replacementRange: a.textView.selectedRange())
        a.view.layOut()
        b.layOut()

        return (
            a.stack.decorations.vendedParagraphs, b.stack.decorations.vendedParagraphs,
            (a.stack.characterEdits - editsBefore.0, b.stack.characterEdits - editsBefore.1)
        )
    }

    @Test func keystrokeRegeneratesBoundedParagraphsPerViewAfterFoldAll() async {
        // Why 32 KB and 256 KB: an 8× ratio is enough to tell a bounded cost from a walk, and the 1 MB buffer this
        // used to run on held the main actor for long enough on macOS 26.2 to starve other suites' yield-based
        // waits (Changes review's `theBoxInTheShownModeTakesTheCaret`, in the full Tart run).
        let small = await keystrokeCost(length: 32_000)
        let large = await keystrokeCost(length: 256_000)

        #expect(large.a > 0 && large.b > 0, "the keystroke's own paragraph is regenerated in both views")
        for count in [large.a, large.b, small.a, small.b] { #expect(count <= Self.paragraphsPerView) }
        #expect(large.a <= small.a + Self.sizeSlack)
        #expect(large.b <= small.b + Self.sizeSlack)
        #expect(large.edits.0 == 1 && large.edits.1 == 1, "one forwarded edit per view")
    }

    // MARK: - Fold All refreshes one span

    @Test func foldAllRefreshIsOneSpan() async {
        let blocks = LeoFoldTestRig.blocks(400)
        let rig = LeoFoldTestRig(text: blocks.text, ranges: blocks.ranges)
        defer { rig.close() }
        let storage = rig.stack.contentStorage as? LeoEditorContentStorage
        let before = storage?.processEditingCalls ?? 0

        await rig.controller.foldAll()
        rig.view.layOut()

        #expect(rig.stack.projection.hiddenRanges.count == 400, "every block folded")
        #expect(
            (storage?.processEditingCalls ?? 0) - before <= Self.passesForOneSpan,
            "400 folds are one refresh over their span, not one pass each")
        #expect(storage?.attributePassesOutsideTransaction == 0)
    }

    /// Why: one editing transaction for the span, plus the first line's own layout when the span starts
    /// there. A pass per fold would be 400.
    private static let passesForOneSpan = 3

    // MARK: - 200 carets

    @Test func twoHundredCaretsKeystrokeIsOneStorageEdit() throws {
        let rig = Rig(LeoEditorBuffer(text: Rig.numbered(400)))
        defer { rig.close() }
        rig.textView.isMultiCursorEnabled = true
        let controller = try #require(rig.textView.multiCursor)
        controller.setSelection(LeoMultiSelection((0..<200).map { LeoCaret(rig.start(ofLine: $0) + 2) }))
        let editsBefore = rig.stack.characterEdits

        rig.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))

        #expect(rig.stack.characterEdits - editsBefore == 1, "200 insertions reach the storage as one edit")
        #expect(rig.buffer.text.hasPrefix("lixne 0\nlixne 1\n"))
        #expect(controller.cursorCount == 200)
        #expect(rig.buffer.lineIndex == LeoLineIndex(rig.buffer.text), "the in-place batch update kept the line index in step with the text")
    }

    // MARK: - Helpers

    /// `func fN() {…}` blocks (`LeoFoldTestRig.blocks`) to about `length` UTF-16 units.
    private static func blocks(forLength length: Int) -> (text: String, ranges: [LeoFoldRange]) {
        LeoFoldTestRig.blocks(max(length / 50, 1))
    }
}
