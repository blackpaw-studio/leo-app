import Combine
import Foundation

@testable import Ghostty
@testable import LeoKit

/// Builds change-set fixtures: listed rows (what a list returns) and loaded rows (what a diff returns).
enum LeoChangesFixtures {
    static func diff(
        _ path: String, old: [String] = ["a", "b", "c"], new: [String] = ["a", "B", "c"], status: LeoFileChangeStatus = .modified,
        binary: Bool = false, newBlob: String? = nil
    ) -> LeoFileDiff {
        var hunks: [LeoHunk] = []
        if !binary, case .hunks(let built)? = try? LeoHunkBuilder.hunks(old: old.joined(separator: "\n") + "\n", new: new.joined(separator: "\n") + "\n") {
            hunks = built
        }
        return LeoFileDiff(
            path: path, oldPath: nil, status: status, similarity: nil, oldMode: nil, newMode: nil, isBinary: binary,
            isSubmodule: false, hunks: hunks, isValidUTF8: true, oldBlob: nil, newBlob: newBlob)
    }

    static func listed(_ path: String, add: Int? = 1, del: Int? = 1, status: LeoFileChangeStatus = .modified, binary: Bool = false) -> LeoChangedFile {
        LeoChangedFile(diff: diff(path, status: status, binary: binary).withoutHunks, state: .listed, additions: add, deletions: del)
    }

    static func loaded(
        _ path: String, old: [String] = ["a", "b", "c"], new: [String] = ["a", "B", "c"], add: Int? = 1, del: Int? = 1,
        status: LeoFileChangeStatus = .modified, binary: Bool = false, newBlob: String? = nil
    ) -> LeoChangedFile {
        LeoChangedFile(
            diff: diff(path, old: old, new: new, status: status, binary: binary, newBlob: newBlob), state: .loaded,
            additions: binary ? nil : add, deletions: binary ? nil : del)
    }

    static func set(
        _ files: [LeoChangedFile], scope: LeoDiffScope = .allChanges, base: String? = "main", fallback: LeoChangeFallback? = nil
    ) -> LeoChangeSet {
        LeoChangeSet(
            scope: scope, base: base, mergeBase: fallback == nil ? "mb" : nil, head: .branch("feat"), fallback: fallback, files: files,
            capturedAt: Date(timeIntervalSince1970: 0))
    }
}

extension LeoFileDiff {
    var withoutHunks: LeoFileDiff {
        LeoFileDiff(
            path: path, oldPath: oldPath, status: status, similarity: similarity, oldMode: oldMode, newMode: newMode,
            isBinary: isBinary, isSubmodule: isSubmodule, hunks: [], isValidUTF8: isValidUTF8, oldBlob: oldBlob, newBlob: newBlob)
    }
}

/// A change source the test programs and inspects.
final class LeoFakeChangesSource: LeoChangesSource, @unchecked Sendable {
    enum Call: Equatable {
        case root, probe(skipping: Set<String>), list(LeoDiffScope), diffs([String], includeLarge: Bool)
    }

    struct State {
        var root: String? = "/repo"
        /// The folder's place inside the repository.
        var prefix = ""
        var probe = LeoChangesProbe(head: "h1", entries: [])
        /// What a list returns, per scope.
        var lists: [LeoDiffScope: LeoChangeSet] = [:]
        /// What a diff returns for a path.
        var loaded: [String: LeoChangedFile] = [:]
        var failure: Error?
        var diffFailures: [Set<String>: Error] = [:]
        /// Diff calls past `gateAfterCalls` wait here before they answer.
        var diffGate: LeoDiffGate?
        var gateAfterCalls = 0
        var binarySizes: [String: UInt64] = [:]
        /// What the scope menu's lists return, and the bases "Compare with…" set.
        var commits: [LeoGitCommit] = []
        var branches: [String] = []
        var bases: [String] = []
    }

    private let lock = NSLock()
    private var state = State()
    private var log: [Call] = []

    init(_ configure: (inout State) -> Void = { _ in }) { configure(&state) }

    var calls: [Call] { lock.withLock { log } }
    var diffCalls: [[String]] { calls.compactMap { if case .diffs(let paths, _) = $0 { paths } else { nil } } }
    var probeSkips: [Set<String>] { calls.compactMap { if case .probe(let skipping) = $0 { skipping } else { nil } } }
    var listCalls: Int { calls.filter { if case .list = $0 { true } else { false } }.count }
    var bases: [String] { lock.withLock { state.bases } }
    func update(_ body: (inout State) -> Void) { lock.withLock { body(&state) } }
    func clearCalls() { lock.withLock { log = [] } }

    private func record(_ call: Call) throws -> State {
        try lock.withLock {
            log.append(call)
            if let failure = state.failure { throw failure }
            return state
        }
    }

    func repositoryRoot() async throws -> String? { try record(.root).root }
    func workspacePrefix() async throws -> String { lock.withLock { state.prefix } }
    func probe(skipping: Set<String>) async throws -> LeoChangesProbe { try record(.probe(skipping: skipping)).probe }

    func changeList(_ scope: LeoDiffScope, hideWhitespace: Bool) async throws -> LeoChangeSet {
        let snapshot = try record(.list(scope))
        return snapshot.lists[scope] ?? LeoChangesFixtures.set([], scope: scope)
    }

    func fileDiffs(_ files: [LeoChangedFile], in set: LeoChangeSet, hideWhitespace: Bool, includeLarge: Bool) async throws -> [LeoChangedFile] {
        let paths = files.map(\.path)
        let snapshot = try record(.diffs(paths, includeLarge: includeLarge))
        if let gate = snapshot.diffGate, diffCalls.count > snapshot.gateAfterCalls { await gate.wait() }
        if let error = snapshot.diffFailures.first(where: { $0.key.isSubset(of: Set(paths)) })?.value { throw error }
        return files.map { snapshot.loaded[$0.path] ?? LeoChangesFixtures.loaded($0.path) }
    }

    func binarySize(of path: String) async -> UInt64? { lock.withLock { state.binarySizes[path] } }

    func commits(from mergeBase: String) async throws -> [LeoGitCommit] { try lock.withLock { try fail(); return state.commits } }
    func localBranches() async throws -> [String] { try lock.withLock { try fail(); return state.branches } }
    func setBase(_ ref: String) async throws {
        try lock.withLock {
            try fail()
            state.bases.append(ref)
        }
    }

    private func fail() throws { if let failure = state.failure { throw failure } }
}

/// A sleeper the test fires by hand and a way to wait for a task to park in it.
@MainActor
func leoWaitUntil(_ condition: @MainActor () -> Bool) async {
    // Each round also takes a turn of the main run loop, so a starved host that delays the work's
    // main-actor hops can't run the budget out before the work gets a chance to run.
    for _ in 0..<2_000 where !condition() {
        await Task.yield()
        await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
    }
}

@MainActor
final class LeoChangesRig {
    let source: LeoFakeChangesSource
    let sleeper = LeoDebounceSleeper()
    let working = CurrentValueSubject<Bool, Never>(false)
    let saves = PassthroughSubject<LeoEditorFileID, Never>()
    let connection = CurrentValueSubject<Bool, Never>(true)
    let directory: URL
    var sendResults: [LeoAgentSendResult] = []
    /// While set, a send records its text and then waits here.
    var sendGate: LeoDiffGate?
    private(set) var sentTexts: [String] = []
    let target = LeoAgentTarget(machineID: "local", machineName: "This Mac", agent: "alfred")
    private(set) var model: LeoChangesModel!
    private var durations: [Duration] = []
    var sleepDurations: [Duration] { durations }

    /// The review the rig's models share, as one agent's windows do.
    private(set) var session: LeoReviewSession!

    init(_ source: LeoFakeChangesSource, directory: URL? = nil, configure: (inout LeoChangesDependencies) -> Void = { _ in }) {
        self.source = source
        self.directory = directory ?? FileManager.default.temporaryDirectory.appendingPathComponent("leo-review-\(UUID().uuidString)", isDirectory: true)
        session = makeSession()
        model = makeModel(configure: configure)
    }

    deinit { try? FileManager.default.removeItem(at: directory) }

    /// A new session over the same files, read back from disk (the app was quit and started again).
    private func makeSession() -> LeoReviewSession {
        LeoReviewSession(
            hostKey: "local", agent: "alfred", drafts: LeoReviewDraftStore(directory: directory),
            send: { [weak self] text in
                let gate = await MainActor.run { () -> LeoDiffGate? in
                    self?.sentTexts.append(text)
                    return self?.sendGate
                }
                await gate?.wait()
                return await MainActor.run {
                    guard let self else { return .agentMissing(LeoAgentTarget(machineID: "x", machineName: "x", agent: "x")) }
                    return self.sendResults.isEmpty ? .sent(self.target) : self.sendResults.removeFirst()
                }
            },
            connection: connection.eraseToAnyPublisher())
    }

    /// The app was quit and started again: a model with its own review state, read back from disk.
    func makeReopenedModel(configure: (inout LeoChangesDependencies) -> Void = { _ in }) -> LeoChangesModel {
        session = makeSession()
        return makeModel(configure: configure)
    }

    /// Another window on the same agent: it shares the rig's review.
    func makeModel(configure: (inout LeoChangesDependencies) -> Void = { _ in }) -> LeoChangesModel {
        let sleeper = sleeper
        var dependencies = LeoChangesDependencies(
            host: .local, source: { [source] in source }, session: session,
            sleep: { [weak self] duration in
                await MainActor.run { self?.durations.append(duration) }
                try await sleeper.sleep(duration)
            },
            agentWorking: working.eraseToAnyPublisher(), documentSaves: saves.eraseToAnyPublisher())
        dependencies.connection = connection.eraseToAnyPublisher()
        configure(&dependencies)
        return LeoChangesModel(dependencies)
    }
}
