import Foundation
import SwiftTreeSitter
import SwiftTreeSitterLayer
import TreeSitterClient

/// Computes a document's fold ranges from a tree Neon keeps current incrementally, without ever
/// piling work up.
///
/// `TreeSitterClient` keeps its layer tree private and exposes only the highlights query, so the
/// engine owns a second client whose root `.highlights` query is the fold query. It sees the same
/// edits as the document's highlighting client and re-parses only what an edit touched.
///
/// - The viewport (what chevrons draw) is one small query on that tree.
/// - The whole document (Fold All) is one query over all of it, cached per revision.
/// - At most one whole-document computation runs at a time. Asks that arrive while it runs share
///   it, and one more follows only if somebody asked again. An ask never loops: it returns the fresh
///   ranges or, when an edit overtook the computation, the last ranges it has, marked stale (the
///   host asks again after its next pause).
@MainActor
final class LeoFoldEngine {
    private let client: TreeSitterClient?
    private let content: @MainActor () -> String
    /// Bumped by every edit.
    private(set) var revision = 0
    private var cache: (revision: Int, ranges: [LeoTreeSitterDocument.FoldRange])?
    private var lineIndex: (revision: Int, task: Task<LeoLineIndex?, Never>)?
    private var worker: Task<Void, Never>?
    private var isWanted = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    // Test seams.
    /// Runs inside a whole-document computation, after its text snapshot is taken (a test parks it there).
    var willCompute: (@MainActor (_ revision: Int) async -> Void)?
    private(set) var computationCount = 0
    private(set) var maxConcurrentComputations = 0
    private var activeComputations = 0

    /// Without a fold query in `configuration` there is no client, and every ask answers no folds.
    init(
        configuration: LanguageConfiguration,
        content: @escaping @MainActor () -> String,
        length: (@MainActor () -> Int)?
    ) {
        self.content = content
        guard let query = configuration.queries[.custom("folds")] else {
            client = nil
            return
        }
        let folds = LanguageConfiguration(configuration.language, name: configuration.name + "-folds", queries: [.highlights: query])
        client = try? TreeSitterClient(
            rootLanguageConfig: folds,
            configuration: .init(
                contentProvider: { LanguageLayer.Content(string: content(), limit: $0) },
                contentSnapshopProvider: { LanguageLayer.ContentSnapshot(string: content(), limit: $0) },
                // The same main-actor contract as the document's own client (see LeoTreeSitterDocument.init).
                lengthProvider: { MainActor.assumeIsolated { length?() ?? content().utf16.count } },
                invalidationHandler: { _ in },
                locationTransformer: { _ in nil }
            )
        )
    }

    func willChange(in range: NSRange) {
        client?.willChangeContent(in: range)
    }

    func didChange(in range: NSRange, delta: Int) {
        revision += 1
        client?.didChangeContent(in: range, delta: delta)
    }

    func ranges(in lines: Range<Int>?) async -> LeoTreeSitterDocument.FoldResult {
        guard client != nil else { return .init(ranges: [], isStale: false) }
        guard let lines else { return await wholeDocument() }
        if let cache, cache.revision == revision { return .init(ranges: Self.touching(lines, in: cache.ranges), isStale: false) }
        return await viewport(lines)
    }

    private static func touching(_ lines: Range<Int>, in ranges: [LeoTreeSitterDocument.FoldRange]) -> [LeoTreeSitterDocument.FoldRange] {
        ranges.filter { $0.startLine < lines.upperBound && $0.endLine >= lines.lowerBound }
    }

    // MARK: Viewport

    private func viewport(_ lines: Range<Int>) async -> LeoTreeSitterDocument.FoldResult {
        let asked = revision
        let snapshot = content()
        if let index = await lineIndex(revision: asked, snapshot: snapshot), asked == revision {
            guard let target = index.utf16Range(ofLines: lines) else { return .init(ranges: [], isStale: false) }
            if let ranges = await query(target, index: index, snapshot: snapshot, revision: asked) {
                return .init(ranges: ranges, isStale: false)
            }
        }
        return .init(ranges: Self.touching(lines, in: cache?.ranges ?? []), isStale: true)
    }

    /// The fold ranges touching `target`, or nil when an edit landed before they were ready.
    private func query(_ target: NSRange, index: LeoLineIndex, snapshot: String, revision asked: Int) async -> [LeoTreeSitterDocument.FoldRange]? {
        guard let client,
              let named = try? await client.highlights(in: target, provider: snapshot.predicateTextProvider),
              asked == revision else { return nil }
        let ranges = await Task.detached(priority: .utility) { index.foldRanges(from: named) }.value
        return asked == revision ? ranges : nil
    }

    /// One line index per revision; a newer revision cancels the one still being built.
    private func lineIndex(revision asked: Int, snapshot: String) async -> LeoLineIndex? {
        if let lineIndex, lineIndex.revision == asked { return await lineIndex.task.value }
        lineIndex?.task.cancel()
        let task = Task.detached(priority: .utility) { LeoLineIndex(snapshot) }
        lineIndex = (asked, task)
        return await task.value
    }

    // MARK: Whole document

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
                if let computed = await computeWholeDocument() { cache = computed }
                activeComputations -= 1
            }
            let ready = waiters
            waiters = []
            ready.forEach { $0.resume() }
        }
        worker = nil
    }

    private func computeWholeDocument() async -> (revision: Int, ranges: [LeoTreeSitterDocument.FoldRange])? {
        let computing = revision
        let snapshot = content()
        await willCompute?(computing)
        guard let index = await lineIndex(revision: computing, snapshot: snapshot), computing == revision,
              let ranges = await query(NSRange(location: 0, length: index.text.length), index: index, snapshot: snapshot, revision: computing)
        else { return nil }
        return (computing, ranges)
    }
}
