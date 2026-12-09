import AppKit
import Foundation
import LeoSyntax
import Testing

@testable import Ghostty
@testable import LeoKit

/// The spec's timing budgets for the M2 engine, on the ~5 MB Swift fixture (`make-large-swift.sh`,
/// ~120k lines) with the real fold ranges from tree-sitter. Optimized builds on an idle host only (`LEO_TEST_OPTIMIZED=1`, Debug with Swift -O):
/// `TEST_RUNNER_LEO_PERF=1 LEO_TEST_OPTIMIZED=1 LEO_TEST_FILTER=LeoEngineM2PerfTests
/// LEO_HOST_TESTS=1 .github/scripts/leo/run-unit-tests.sh`. Each test prints its numbers (`LEO_PERF …`).
///
/// A test that never runs proves nothing: the suite is enabled by `LEO_PERF=1` alone, and an unoptimized
/// build will fail it on purpose.
@MainActor
@Suite("LeoEngineM2 perf", .serialized, .enabled(if: ProcessInfo.processInfo.environment["LEO_PERF"] == "1"))
struct LeoEngineM2PerfTests {
    // MARK: Budgets (the spec's table, "Performance")

    /// Spec: fold all and unfold all each ≤ 100 ms on 5 MB.
    private static let foldAllBudget = Duration.milliseconds(100)
    /// Spec: 200 cursors, one typed character, keystroke-to-display ≤ 50 ms.
    private static let keystrokeBudget = Duration.milliseconds(50)
    /// Spec: no main-thread stall over 50 ms while scrolling. One run-loop pass is one scroll step plus its layout.
    private static let scrollPassBudget = Duration.milliseconds(50)
    /// Not in the spec; the plan's step 8 risk. Vertical movement with 200 carets is a keystroke too, so it gets
    /// the keystroke budget. It asks TextKit where each caret goes, so it is the likeliest to be slow.
    private static let verticalMoveBudget = Duration.milliseconds(50)
    /// Not in the spec: the 200 carets' overlay views have to be placed within a frame's share.
    private static let overlayBudget = Duration.milliseconds(50)

    /// 3 s of scrolling at 60 Hz.
    private static let scrollFrames = 180
    private static let caretCount = 200

    // MARK: Fixture

    private struct Fixture {
        let text: String
        let ranges: [LeoFoldRange]
    }

    /// One fixture per process (generating and parsing 5 MB is the slow part, and none of it is measured).
    private static var cached: Fixture?

    private static func fixture() async throws -> Fixture {
        if let cached { return cached }
        let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        let output = FileManager.default.temporaryDirectory.appendingPathComponent("leo-m2-perf-\(UUID().uuidString).swift")
        defer { try? FileManager.default.removeItem(at: output) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [root.appendingPathComponent("scripts/ide-fixtures/make-large-swift.sh").path, "5000000", output.path]
        try process.run()
        process.waitUntilExit()
        try #require(process.terminationStatus == 0)
        let text = try String(contentsOf: output, encoding: .utf8)
        let document = try #require(LeoTreeSitterDocument(language: .swift, fileExtension: "swift", content: { text }, onInvalidate: { _ in }))
        document.didChange(in: NSRange(location: 0, length: 0), delta: text.utf16.count)
        let parsed = await document.foldRanges(in: nil)
        let fixture = Fixture(text: text, ranges: parsed.compactMap(LeoFoldRange.make(parsed:)))
        try #require(fixture.ranges.count > 20_000)
        cached = fixture
        return fixture
    }

    private static func rig(_ fixture: Fixture, size: NSSize = LeoProjectionTestRig.size) -> LeoFoldTestRig {
        let rig = LeoFoldTestRig(LeoEditorBuffer(text: fixture.text), ranges: fixture.ranges, size: size)
        rig.textView.isMultiCursorEnabled = true
        return rig
    }

    private static func measure(_ body: () async -> Void) async -> Duration {
        await ContinuousClock().measure(body)
    }

    private static func report(_ name: String, _ duration: Duration, budget: Duration) {
        note("\(name): \(duration.formatted(.units(allowed: [.milliseconds], fractionalPart: .show(length: 1)))) (budget \(budget))")
    }

    /// Prints a number, and appends it to the file named by `LEO_PERF_REPORT` (the host's stdout isn't in the run's log).
    private static func note(_ line: String) {
        print("LEO_PERF \(line)")
        guard let path = ProcessInfo.processInfo.environment["LEO_PERF_REPORT"] else { return }
        let data = Data("\(line)\n".utf8)
        if let handle = FileHandle(forWritingAtPath: path) {
            defer { try? handle.close() }
            _ = try? handle.seekToEnd()
            try? handle.write(contentsOf: data)
        } else {
            FileManager.default.createFile(atPath: path, contents: data)
        }
    }

    // MARK: Fold All and Unfold All

    @Test(arguments: [0.0, 0.5])
    func foldAllAndUnfoldAllAreWithinBudget(position: Double) async throws {
        let rig = Self.rig(try await Self.fixture())
        defer { rig.close() }
        rig.view.scroll(toY: rig.textView.frame.height * position)
        // Warm: the first fold pays one-time layout the user has already paid by opening the file.
        await rig.controller.foldAll()
        rig.controller.unfoldAll()
        rig.view.layOut()

        let fold = await Self.measure {
            await rig.controller.foldAll()
            rig.view.layOut()
        }
        let unfold = await Self.measure {
            rig.controller.unfoldAll()
            rig.view.layOut()
        }

        Self.report("fold all @\(position)", fold, budget: Self.foldAllBudget)
        Self.report("unfold all @\(position)", unfold, budget: Self.foldAllBudget)
        #expect(fold <= Self.foldAllBudget)
        #expect(unfold <= Self.foldAllBudget)
    }

    // MARK: Typing with Fold All (LeoFoldModel.applying sorts every range per keystroke)

    @Test func aKeystrokeWithFoldAllIsWithinBudget() async throws {
        let rig = Self.rig(try await Self.fixture())
        defer { rig.close() }
        await rig.controller.foldAll()
        rig.view.layOut()
        rig.textView.setSelectedRange(NSRange(location: rig.start(ofLine: 0) + 2, length: 0))

        let keystroke = await Self.measure {
            rig.textView.insertText("x", replacementRange: rig.textView.selectedRange())
            rig.view.layOut()
        }
        let model = await Self.measure { _ = rig.controller.model.applying(LeoLineEdit(range: 0..<0, replacement: "x"), in: rig.buffer.lineIndex) }

        Self.report("keystroke with Fold All", keystroke, budget: Self.keystrokeBudget)
        Self.note("LeoFoldModel.applying alone (\(rig.controller.model.ranges.count) ranges): \(model)")
        #expect(keystroke <= Self.keystrokeBudget)
    }

    // MARK: 200 carets

    /// ⌘D on the first `Generated1`-style word, repeated until there are `caretCount` carets.
    private static func addCarets(_ textView: LeoEditorTextView) throws -> LeoMultiCursorController {
        let controller = try #require(textView.multiCursor)
        let word = "value"
        let first = (textView.buffer.text as NSString).range(of: word)
        controller.setSelection(LeoMultiSelection([LeoCaret(anchor: first.location, head: NSMaxRange(first))]))
        while controller.cursorCount < caretCount { controller.selectNextOccurrence() }
        return controller
    }

    @Test func twoHundredCaretsKeystrokeIsWithinBudget() async throws {
        let rig = Self.rig(try await Self.fixture())
        defer { rig.close() }
        let setup = await Self.measure { _ = try? Self.addCarets(rig.textView) }
        let controller = try #require(rig.textView.multiCursor)
        rig.view.layOut()
        let lines = controller.selection.carets.map { rig.buffer.lineIndex.line(at: $0.head) }
        Self.note("⌘D ×\(Self.caretCount) (setup, unbudgeted): \(setup); carets on lines \(lines.min() ?? 0)…\(lines.max() ?? 0) of \(rig.buffer.lineIndex.lineCount)")

        let edit = await Self.measure {
            rig.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        let layout = await Self.measure { rig.view.layOut() }
        let keystroke = edit + layout

        Self.report("200 carets keystroke (edit \(edit.formatted(.units(allowed: [.milliseconds]))), display \(layout.formatted(.units(allowed: [.milliseconds]))))", keystroke, budget: Self.keystrokeBudget)
        #expect(controller.cursorCount == Self.caretCount)
        #expect(keystroke <= Self.keystrokeBudget)
    }

    /// The spec's 200-caret keystroke with the carets spread over the whole document, first line to last: one
    /// storage edit then spans the file, and the highlighter, decorator and layout see that span. Measured
    /// end to end, through the next run-loop turns, on a buffer with tree-sitter highlighting running.
    @Test func twoHundredCaretsAcrossTheWholeDocumentKeystrokeIsWithinBudget() async throws {
        let fixture = try await Self.fixture()
        let rig = LeoFoldTestRig(
            LeoEditorBuffer(text: fixture.text, language: .swift, fileExtension: "swift"), ranges: fixture.ranges)
        defer { rig.close() }
        rig.textView.isMultiCursorEnabled = true
        await rig.textView.highlighting.settled()
        let controller = try #require(rig.textView.multiCursor)
        let lineCount = rig.buffer.lineIndex.lineCount
        let lines = (0..<Self.caretCount).map { $0 * (lineCount - 1) / (Self.caretCount - 1) }
        controller.setSelection(LeoMultiSelection(lines.map { line in
            let range = rig.buffer.lineIndex.range(ofLine: line)!
            return LeoCaret(range.lowerBound + min(3, max(range.count - 1, 0)))
        }))
        rig.view.scroll(toY: 0)
        rig.view.layOut()
        #expect(controller.cursorCount == Self.caretCount)
        let edits = rig.stack.characterEdits

        let keystroke = await Self.measure {
            rig.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
            rig.view.layOut()
            await LeoFoldTestRig.mainQueueTurns()
        }
        let settle = await Self.measure { await rig.textView.highlighting.settled() }

        Self.note("whole-document spread: carets on lines \(lines.first ?? 0)…\(lines.last ?? 0) of \(lineCount)")
        Self.report("200 carets across the whole document, keystroke to next run-loop turns", keystroke, budget: Self.keystrokeBudget)
        Self.note("  then the highlighter settling (async, unbudgeted): \(settle)")
        #expect(rig.stack.characterEdits - edits == 1)
        #expect(keystroke <= Self.keystrokeBudget)
    }

    /// The cross-step review's gap: the spread of 200 carets after Fold All. The carets sit on rows the view
    /// shows (what the UI allows: a caret never rests in folded text), so the keystroke goes through the fold
    /// model, the projection and the reconcile for every caret, over every fold.
    @Test func twoHundredCaretsOnShownRowsAfterFoldAllKeystrokeIsWithinBudget() async throws {
        let keystroke = try await Self.keystrokeAfterFoldAll(caretsInsideFolds: false)
        #expect(keystroke <= Self.keystrokeBudget)
    }

    /// Why 200 ms, not 50: carets reach folded text only by a word move across a fold or a fold made around
    /// them during IME composition, and the keystroke then opens each fold they sit in. That is one event, not
    /// the steady state, and it lays the whole view out again once for all of them (it did once per caret, 55 ms
    /// each). The budget allows that one layout and the keystroke on top of it.
    @Test func twoHundredCaretsInsideFoldsAfterFoldAllKeystrokeIsWithinTheRevealBudget() async throws {
        let keystroke = try await Self.keystrokeAfterFoldAll(caretsInsideFolds: true)
        #expect(keystroke <= Self.revealKeystrokeBudget)
    }

    private static let revealKeystrokeBudget = Duration.milliseconds(200)

    /// One keystroke at `caretCount` carets spread over the 5 MB document after Fold All, end to end (storage
    /// edit, display, the next run-loop turns). With `caretsInsideFolds` the carets stay where they fall,
    /// nearly all in folded text; without, each moves to the shown row nearest it.
    private static func keystrokeAfterFoldAll(caretsInsideFolds: Bool) async throws -> Duration {
        let fixture = try await Self.fixture()
        let rig = LeoFoldTestRig(
            LeoEditorBuffer(text: fixture.text, language: .swift, fileExtension: "swift"), ranges: fixture.ranges)
        defer { rig.close() }
        rig.textView.isMultiCursorEnabled = true
        await rig.textView.highlighting.settled()
        await rig.controller.foldAll()
        let controller = try #require(rig.textView.multiCursor)
        let lineCount = rig.buffer.lineIndex.lineCount
        let spread = (0..<caretCount).map { $0 * (lineCount - 1) / (caretCount - 1) }
        let shown = (0..<lineCount).filter { if case .visible = rig.stack.projection.role(ofLine: $0) { true } else { false } }
        let lines = caretsInsideFolds ? spread : spread.map { shown[$0 * (shown.count - 1) / (lineCount - 1)] }
        controller.setSelection(LeoMultiSelection(lines.map { line in
            let range = rig.buffer.lineIndex.range(ofLine: line)!
            return LeoCaret(range.lowerBound + min(3, max(range.count - 1, 0)))
        }))
        rig.view.scroll(toY: 0)
        rig.view.layOut()
        let carets = controller.cursorCount
        let edits = rig.stack.characterEdits
        let shows = rig.stack.projectionShows
        let scans = rig.controller.reconcileScans

        let keystroke = await Self.measure {
            rig.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
            rig.view.layOut()
            await LeoFoldTestRig.mainQueueTurns()
        }

        let kind = caretsInsideFolds ? "inside folds" : "on shown rows"
        Self.note("after Fold All, carets \(kind): \(carets) on lines \(lines.first ?? 0)…\(lines.last ?? 0) of \(lineCount), \(rig.controller.model.ranges.count) fold ranges, \(rig.stack.projectionShows - shows) shows, \(rig.controller.reconcileScans - scans) reconcile scans")
        Self.report("200 carets across the whole document after Fold All, \(kind), keystroke to next run-loop turns", keystroke, budget: caretsInsideFolds ? revealKeystrokeBudget : keystrokeBudget)
        #expect(carets == caretCount)
        #expect(rig.stack.characterEdits - edits == 1)
        return keystroke
    }

    /// The same keystroke with no fold controller on the view: what the fold model adds is the difference.
    @Test func twoHundredCaretsKeystrokeWithoutFoldsForComparison() async throws {
        let fixture = try await Self.fixture()
        let rig = LeoProjectionTestRig(LeoEditorBuffer(text: fixture.text))
        defer { rig.close() }
        rig.textView.isMultiCursorEnabled = true
        _ = try Self.addCarets(rig.textView)
        rig.layOut()

        let edit = await Self.measure {
            rig.textView.insertText("x", replacementRange: NSRange(location: NSNotFound, length: 0))
        }
        let layout = await Self.measure { rig.layOut() }

        Self.note("200 carets keystroke, no fold controller (edit \(edit.formatted(.units(allowed: [.milliseconds]))), display \(layout.formatted(.units(allowed: [.milliseconds]))))")
    }

    /// 200 carets on consecutive lines, all in view in a tall window.
    private static func stackedCarets(_ rig: LeoFoldTestRig) throws -> LeoMultiCursorController {
        let controller = try #require(rig.textView.multiCursor)
        // Inside each line (column 8, or its end when shorter): a caret that spilled onto the next line would
        // legitimately merge with that line's own caret when both move down.
        controller.setSelection(LeoMultiSelection((0..<caretCount).map { index in
            let line = index + 10
            return LeoCaret(rig.start(ofLine: line) + min(8, max(rig.end(ofLine: line) - rig.start(ofLine: line), 0)))
        }))
        return controller
    }

    @Test func verticalMovementWithTwoHundredCaretsIsWithinBudget() async throws {
        // Tall, so every caret's line is laid out: vertical movement is what is measured, not scrolling.
        let rig = Self.rig(try await Self.fixture(), size: NSSize(width: LeoProjectionTestRig.size.width, height: 4_000))
        defer { rig.close() }
        let controller = try Self.stackedCarets(rig)
        rig.view.layOut()
        #expect(controller.cursorCount == Self.caretCount)

        let move = await Self.measure { rig.textView.doCommand(by: #selector(NSResponder.moveDown(_:))) }
        let back = await Self.measure { rig.textView.doCommand(by: #selector(NSResponder.moveUp(_:))) }

        Self.report("moveDown, 200 carets", move, budget: Self.verticalMoveBudget)
        Self.report("moveUp, 200 carets", back, budget: Self.verticalMoveBudget)
        #expect(controller.cursorCount == Self.caretCount, "carets on distinct lines stay distinct moving down and back")
        #expect(move <= Self.verticalMoveBudget)
        #expect(back <= Self.verticalMoveBudget)
    }

    @Test func overlayDrawingWithTwoHundredCaretsIsWithinBudget() async throws {
        // A window tall enough that every caret is in the viewport: the worst case for placing views.
        let tall = LeoProjectionTestRig.size.width
        let rig = Self.rig(try await Self.fixture(), size: NSSize(width: tall, height: 4_000))
        defer { rig.close() }
        let controller = try Self.stackedCarets(rig)
        rig.view.layOut()

        let draw = await Self.measure { controller.caretOverlay.refresh() }

        Self.report("caret overlay refresh, 200 carets", draw, budget: Self.overlayBudget)
        #expect(draw <= Self.overlayBudget)
    }

    // MARK: Scrolling, folded

    @Test func scrollingFoldedHasNoStallOverBudget() async throws {
        let rig = Self.rig(try await Self.fixture())
        defer { rig.close() }
        await rig.controller.foldAll()
        rig.view.layOut()
        let height = rig.textView.frame.height
        let step = height / Double(Self.scrollFrames * 2)

        var worst = Duration.zero
        for frame in 0..<Self.scrollFrames {
            let pass = await Self.measure { rig.view.scroll(toY: step * Double(frame) + height / 4) }
            worst = max(worst, pass)
        }

        Self.report("longest scroll pass over \(Self.scrollFrames) frames, folded", worst, budget: Self.scrollPassBudget)
        #expect(worst <= Self.scrollPassBudget)
    }
}
