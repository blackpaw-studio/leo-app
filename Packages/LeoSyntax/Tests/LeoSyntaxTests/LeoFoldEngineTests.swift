import Foundation
import Testing

@testable import LeoSyntax

/// Edits that keep arriving must neither stall a fold ask nor pile computations up.
@MainActor
@Suite("LeoFoldEngine")
struct LeoFoldEngineTests {
    private final class Box {
        var text = "func one() {\n    work()\n}\n"
    }

    /// Parks a computation inside the engine until the test lets it go, with no timing.
    @MainActor
    private final class Parking {
        private(set) var started: [Int] = []
        private var startWaiters: [CheckedContinuation<Void, Never>] = []
        private var parked: [CheckedContinuation<Void, Never>] = []

        func park(_ revision: Int) async {
            started.append(revision)
            let waiting = startWaiters
            startWaiters = []
            waiting.forEach { $0.resume() }
            await withCheckedContinuation { parked.append($0) }
        }

        func waitUntilStarted(_ count: Int) async {
            while started.count < count { await withCheckedContinuation { startWaiters.append($0) } }
        }

        func releaseAll() {
            let held = parked
            parked = []
            held.forEach { $0.resume() }
        }
    }

    private func document(_ box: Box) throws -> LeoTreeSitterDocument {
        try #require(LeoTreeSitterDocument(
            language: .swift, fileExtension: "swift", content: { box.text }, onInvalidate: { _ in }))
    }

    private func appendFunction(_ document: LeoTreeSitterDocument, _ box: Box) {
        let end = (box.text as NSString).length
        let suffix = "func more() {\n    work()\n}\n"
        document.willChange(in: NSRange(location: end, length: 0))
        box.text += suffix
        document.didChange(in: NSRange(location: end, length: 0), delta: (suffix as NSString).length)
    }

    @Test("an edit that lands mid-computation gets the last ranges back, marked stale, without another parse")
    func overtakenAskReturnsStaleRanges() async throws {
        let box = Box()
        let document = try document(box)
        let fresh = await document.foldResult()
        #expect(!fresh.isStale)
        #expect(fresh.ranges.map(\.startLine) == [0])

        let parking = Parking()
        document.folds.willCompute = { await parking.park($0) }
        appendFunction(document, box)
        let ask = Task { await document.foldResult() }
        await parking.waitUntilStarted(1)
        appendFunction(document, box)
        appendFunction(document, box)
        parking.releaseAll()
        let stale = await ask.value

        #expect(stale.isStale)
        #expect(stale.ranges.map(\.startLine) == [0])
        #expect(document.folds.computationCount == 2)
    }

    @Test("asks that arrive while a computation runs share it, and only one computation is ever in flight")
    func onlyOneComputationInFlight() async throws {
        let box = Box()
        let document = try document(box)
        let parking = Parking()
        document.folds.willCompute = { await parking.park($0) }

        let first = Task { await document.foldResult() }
        await parking.waitUntilStarted(1)
        appendFunction(document, box)
        let second = Task { await document.foldResult() }
        let third = Task { await document.foldResult() }
        parking.releaseAll()
        let overtaken = await [first.value, second.value, third.value]
        #expect(overtaken.allSatisfy { $0.isStale && $0.ranges.isEmpty })

        // The asks that came in during the first computation get one more, for the latest text.
        await parking.waitUntilStarted(2)
        let last = Task { await document.foldResult() }
        parking.releaseAll()
        let result = await last.value

        #expect(!result.isStale)
        #expect(result.ranges.map(\.startLine) == [0, 3])
        #expect(document.folds.computationCount == 2)
        #expect(document.folds.maxConcurrentComputations == 1)
    }
}
