import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// A fold parse the test controls: the ranges it answers, whether they are
/// stale, and how often it was asked.
@MainActor
final class LeoStubFoldRanges {
    var result: LeoFoldRangeSource.Result
    private(set) var queries = 0

    init(_ ranges: [LeoFoldRange]) {
        result = LeoFoldRangeSource.Result(ranges: ranges, isStale: false)
    }

    var source: LeoFoldRangeSource {
        LeoFoldRangeSource { [self] in
            queries += 1
            return result
        }
    }
}

/// A pause that passes only when the test says so (no wall clock).
@MainActor
final class LeoManualPause {
    private var waiting: [CheckedContinuation<Void, Error>] = []

    var pending: Int { waiting.count }

    func sleep(_ duration: Duration) async throws {
        try await withCheckedThrowingContinuation { waiting.append($0) }
    }

    /// Every pause under way ends.
    func pass() {
        let ready = waiting
        waiting = []
        ready.forEach { $0.resume() }
    }

    func cancelAll() {
        let ready = waiting
        waiting = []
        ready.forEach { $0.resume(throwing: CancellationError()) }
    }
}

/// An editor-tab view of a buffer with its fold controller, fed by a stub
/// parse, hosted like `LeoProjectionTestRig`.
@MainActor
final class LeoFoldTestRig {
    let view: LeoProjectionTestRig
    let parse: LeoStubFoldRanges
    let pause = LeoManualPause()
    let controller: LeoFoldController

    init(_ buffer: LeoEditorBuffer, ranges: [LeoFoldRange], size: NSSize = LeoProjectionTestRig.size) {
        view = LeoProjectionTestRig(buffer, size: size)
        parse = LeoStubFoldRanges(ranges)
        let pause = pause
        controller = LeoFoldController.install(on: view.textView, source: parse.source) { try await pause.sleep($0) }!
    }

    convenience init(text: String = LeoFoldTestRig.text, ranges: [LeoFoldRange] = LeoFoldTestRig.ranges) {
        self.init(LeoEditorBuffer(text: text), ranges: ranges)
    }

    var textView: LeoEditorTextView { view.textView }
    var stack: LeoEditorViewStack { view.stack }
    var buffer: LeoEditorBuffer { view.buffer }

    func close() {
        pause.cancelAll()
        view.close()
    }

    func start(ofLine line: Int) -> Int { view.start(ofLine: line) }

    /// Where `line`'s text ends, before its line break.
    func end(ofLine line: Int) -> Int {
        view.start(ofLine: line + 1) - 1
    }

    func isFolded(_ startLine: Int) -> Bool {
        controller.model.isFolded(startLine: startLine)
    }

    /// The lines the view hides.
    var hiddenLines: [Range<Int>] { stack.projection.hiddenRanges.map(\.lines) }

    /// Lines laid out over the visible text that the projection hides (always none).
    var hiddenLinesDrawn: [Int] {
        view.visibleFragments.map(\.line).filter { stack.projection.role(ofLine: $0) != .visible }
    }

    /// The text of 0-based `line`, without its line break.
    func text(ofLine line: Int) -> String {
        let string = buffer.text as NSString
        let range = buffer.lineIndex.range(ofLine: line)!
        return string.substring(with: NSRange(location: range.lowerBound, length: range.count))
            .trimmingCharacters(in: .newlines)
    }

    /// Lets everything already queued on the main queue run, and what that queues in turn.
    static func mainQueueTurns(_ count: Int = 3) async {
        for _ in 0..<count {
            await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
        }
    }

    /// `struct S` (lines 1–11) holding `init` (2–4, which folds to one row:
    /// `init(id: Int) { ··· 1 line }`) and `f()` (5–9), as mockup 02 draws them.
    nonisolated static let text = """
    let a = 0
    struct S {
        init(id: Int) {
            self.id = id
        }
        func f() {
            one()
            two()
            three()
        }
        var id: Int
    }
    let b = 1
    """

    nonisolated static let ranges: [LeoFoldRange] = [
        LeoFoldRange.make(startLine: 1, endLine: 11, closingLineText: "}")!,
        LeoFoldRange.make(startLine: 2, endLine: 4, closingLineText: "    }")!,
        LeoFoldRange.make(startLine: 5, endLine: 9, closingLineText: "    }")!,
    ]

    /// `blocks` functions of five lines each (header, two body lines, `}`,
    /// a blank line) and their ranges: block `n`'s header is line `5n`.
    static func blocks(_ count: Int) -> (text: String, ranges: [LeoFoldRange]) {
        let text = (0..<count).map { "func f\($0)() {\n    let a = \($0)\n    let b = \($0)\n}\n" }.joined(separator: "\n")
        let ranges = (0..<count).compactMap { LeoFoldRange.make(startLine: 5 * $0, endLine: 5 * $0 + 3, closingLineText: "}") }
        return (text, ranges)
    }
}
