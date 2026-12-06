import Combine
import Foundation
import LeoKit

/// What `HEAD` holds for a file, as the change bars see it.
enum LeoHeadBlob: Equatable, Sendable {
    /// The committed text.
    case text(String)
    /// In a repository but not at `HEAD` (never committed): every line is added.
    case untracked
    /// No bars here: not a repository, a file outside the agent's repo, a non-agent row, or
    /// bytes that aren't text.
    case unavailable
    /// The lookup failed (disconnected, timed out): keep whatever the bars show.
    case failed
}

/// Where a file's `HEAD` text comes from.
@MainActor
protocol LeoHeadBlobSource: AnyObject {
    func head(for file: LeoEditorFileID) async -> LeoHeadBlob
    /// The branch checked out in `file`'s repository (nil: detached, no repository, or unknown).
    func branch(for file: LeoEditorFileID) async -> String?
}

extension LeoHeadBlobSource {
    func branch(for file: LeoEditorFileID) async -> String? { nil }
}

/// Change bars for the open files of a row: the diff of each buffer against its `HEAD` text
/// (engine spec, "Gutter"). It fetches a file's `HEAD` once and keeps it until
/// `refreshHead` (save, reload, window key), diffs 150 ms after the last edit on a background
/// task, and drops a diff a newer edit has overtaken. While a file's host is offline
/// (`isFrozen`) nothing changes, so the bars hold their last state.
@MainActor
final class LeoChangeBarsModel {
    typealias Diff = @Sendable (String, String) async throws -> LeoLineDiffResult

    struct Update: Equatable {
        let file: LeoEditorFileID
        let changes: [LeoLineChange]
    }

    static let debounce: Duration = .milliseconds(150)

    /// The Myers diff on a utility task that follows this task's cancellation, so a newer edit
    /// stops it between steps.
    static let defaultDiff: Diff = { old, new in
        let task = Task.detached(priority: .utility) { try LeoLineDiff.changes(from: old, to: new) }
        return try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    /// Every change to any file's bars, as it lands.
    let updates = PassthroughSubject<Update, Never>()

    private struct Entry {
        var text: @MainActor () -> String
        var head: LeoHeadBlob?
        /// `HEAD` may have moved: fetch it again before the next diff.
        var needsHead = true
        var changes: [LeoLineChange] = []
        /// Bumped by every request; only the newest request's result is applied.
        var generation = 0
        var task: Task<Void, Never>?
    }

    private let source: any LeoHeadBlobSource
    private let sleep: @Sendable (Duration) async throws -> Void
    private let diff: Diff
    private let isFrozen: @MainActor (LeoEditorFileID) -> Bool
    private var entries: [LeoEditorFileID: Entry] = [:]

    init(
        source: any LeoHeadBlobSource,
        sleep: @escaping @Sendable (Duration) async throws -> Void = { try await Task.sleep(for: $0) },
        diff: @escaping Diff = LeoChangeBarsModel.defaultDiff,
        isFrozen: @escaping @MainActor (LeoEditorFileID) -> Bool = { _ in false }
    ) {
        self.source = source
        self.sleep = sleep
        self.diff = diff
        self.isFrozen = isFrozen
    }

    /// Whether `file` is open here (it holds its `HEAD` text until closed).
    func isTracking(_ file: LeoEditorFileID) -> Bool { entries[file] != nil }

    func changes(for file: LeoEditorFileID) -> [LeoLineChange] { entries[file]?.changes ?? [] }

    /// Whether `file`'s host is offline: the bars hold, and the status bar says so.
    func isOffline(_ file: LeoEditorFileID) -> Bool { isFrozen(file) }

    func branch(for file: LeoEditorFileID) async -> String? { await source.branch(for: file) }

    /// Starts tracking `file`: fetches its `HEAD` and diffs `text()` now. A file already tracked
    /// (shown again, or by a second group) keeps its bars and refetches `HEAD`, which may have
    /// moved since it was last shown.
    func open(_ file: LeoEditorFileID, text: @escaping @MainActor () -> String) {
        var entry = entries[file] ?? Entry(text: text)
        entry.text = text
        entry.needsHead = true
        entries[file] = entry
        schedule(file, debounced: false)
    }

    /// The buffer changed: re-diff after the debounce.
    func textChanged(_ file: LeoEditorFileID) {
        schedule(file, debounced: true)
    }

    /// `HEAD` may have moved (a save, a reload, the window becoming key): refetch and re-diff.
    func refreshHead(_ file: LeoEditorFileID) {
        guard entries[file] != nil else { return }
        entries[file]?.needsHead = true
        schedule(file, debounced: false)
    }

    func close(_ file: LeoEditorFileID) {
        entries.removeValue(forKey: file)?.task?.cancel()
    }

    private func schedule(_ file: LeoEditorFileID, debounced: Bool) {
        guard var entry = entries[file] else { return }
        entry.task?.cancel()
        entry.generation += 1
        let generation = entry.generation
        entry.task = Task { [weak self] in
            if debounced, let sleep = self?.sleep {
                do { try await sleep(Self.debounce) } catch { return }
            }
            await self?.run(file, generation: generation)
        }
        entries[file] = entry
    }

    private func isCurrent(_ file: LeoEditorFileID, _ generation: Int) -> Bool {
        !Task.isCancelled && entries[file]?.generation == generation && !isFrozen(file)
    }

    private func run(_ file: LeoEditorFileID, generation: Int) async {
        guard isCurrent(file, generation) else { return }
        if entries[file]?.needsHead != false {
            let fetched = await source.head(for: file)
            guard isCurrent(file, generation) else { return }
            if fetched != .failed {
                entries[file]?.head = fetched
                entries[file]?.needsHead = false
            }
        }
        // A failed lookup keeps the last `HEAD` (and so the last bars); with none, nothing to show.
        guard let head = entries[file]?.head else { return }
        let base: String
        switch head {
        case .text(let text): base = text
        case .untracked:
            // Every line is added, however many: no diff to give up on.
            guard let text = entries[file]?.text() else { return }
            apply(Self.allAdded(text), to: file)
            return
        case .unavailable: apply([], to: file); return
        case .failed: return
        }
        guard let text = entries[file]?.text() else { return }
        let result: LeoLineDiffResult
        do { result = try await diff(base, text) } catch { return }
        guard isCurrent(file, generation) else { return }
        switch result {
        case .changes(let changes): apply(changes, to: file)
        case .tooLarge: apply([], to: file)
        }
    }

    /// One added bar over every line of `text`; a final line without a terminator counts.
    private static func allAdded(_ text: String) -> [LeoLineChange] {
        let newlines = text.utf8.reduce(0) { $0 + ($1 == 0x0A ? 1 : 0) }
        let lines = newlines + (text.utf8.last.map { $0 != 0x0A ? 1 : 0 } ?? 0)
        return lines == 0 ? [] : [.added(lines: 0..<lines)]
    }

    private func apply(_ changes: [LeoLineChange], to file: LeoEditorFileID) {
        guard entries[file]?.changes != changes else { return }
        entries[file]?.changes = changes
        updates.send(Update(file: file, changes: changes))
    }
}
