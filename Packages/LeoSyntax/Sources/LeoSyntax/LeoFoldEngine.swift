import Foundation
import SwiftTreeSitter

/// Computes a document's fold ranges without ever piling work up. At most one computation runs at
/// a time; asks that arrive while it runs share it, and one more follows only if somebody asked
/// again. An ask never loops: it returns the fresh ranges or, when an edit overtook the
/// computation, the last ranges it has, marked stale (the host asks again after its next pause).
@MainActor
final class LeoFoldEngine {
    private let source: LeoTreeSitterDocument.FoldSource
    private let content: @MainActor () -> String
    /// Bumped by every edit.
    private(set) var revision = 0
    private var cache: (revision: Int, ranges: [LeoTreeSitterDocument.FoldRange])?
    private var worker: Task<Void, Never>?
    private var isWanted = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    // Test seams.
    /// Runs inside a computation, after its text snapshot is taken (a test parks it there).
    var willCompute: (@MainActor (_ revision: Int) async -> Void)?
    private(set) var computationCount = 0
    private(set) var maxConcurrentComputations = 0
    private var activeComputations = 0

    init(source: LeoTreeSitterDocument.FoldSource, content: @escaping @MainActor () -> String) {
        self.source = source
        self.content = content
    }

    func didChange() {
        revision += 1
    }

    func ranges(in lines: Range<Int>?) async -> LeoTreeSitterDocument.FoldResult {
        let whole = await wholeDocument()
        guard let lines else { return whole }
        return .init(ranges: whole.ranges.filter { $0.startLine < lines.upperBound && $0.endLine >= lines.lowerBound }, isStale: whole.isStale)
    }

    private func wholeDocument() async -> LeoTreeSitterDocument.FoldResult {
        if let cache, cache.revision == revision { return .init(ranges: cache.ranges, isStale: false) }
        await withCheckedContinuation { continuation in
            waiters.append(continuation)
            isWanted = true
            if worker == nil { worker = Task { await self.runWorker() } }
        }
        return .init(ranges: cache?.ranges ?? [], isStale: cache?.revision != revision)
    }

    private func runWorker() async {
        while isWanted {
            isWanted = false
            if cache?.revision != revision {
                activeComputations += 1
                maxConcurrentComputations = max(maxConcurrentComputations, activeComputations)
                computationCount += 1
                if let computed = await compute() { cache = computed }
                activeComputations -= 1
            }
            let ready = waiters
            waiters = []
            ready.forEach { $0.resume() }
        }
        worker = nil
    }

    /// The ranges of one text snapshot, or nil when an edit landed before they were ready.
    private func compute() async -> (revision: Int, ranges: [LeoTreeSitterDocument.FoldRange])? {
        let computing = revision
        let snapshot = content()
        await willCompute?(computing)
        let source = source
        let ranges = await Task.detached(priority: .utility) { LeoTreeSitterDocument.foldRanges(in: snapshot, using: source) }.value
        return computing == revision ? (computing, ranges) : nil
    }
}
