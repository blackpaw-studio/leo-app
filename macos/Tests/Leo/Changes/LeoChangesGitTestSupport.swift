import Foundation

@testable import Ghostty
@testable import LeoKit

/// A change source with light git: reads come from the wrapped `LeoFakeChangesSource`, mutations
/// are recorded (and can be made to fail) so a test says what reached git.
final class LeoFakeGitSource: LeoChangesSource, LeoChangesGitActions, @unchecked Sendable {
    enum Call: Equatable {
        case stage(String), unstage(String), stageFiles([String]), unstageFiles([String]), commit(String)
        case discard(String, oldPath: String?)
    }

    struct Git {
        /// A fresh index → worktree diff per path.
        var indexDiffs: [String: LeoFileDiff] = [:]
        var heads: [String: LeoFileBlob] = [:]
        var indexes: [String: LeoFileBlob] = [:]
        var worktrees: [String: String] = [:]
        /// What git has for each file now (Discard's fingerprint); unset reads as empty.
        var fingerprints: [String: LeoGitFingerprint] = [:]
        /// Fresh +/− counts Discard's preview reads; unset falls back to the listed file's.
        var previewCounts: [String: (additions: Int, deletions: Int)] = [:]
        /// The index's signature now; a commit expecting another is refused.
        var indexSignature = "index-1"
        /// Reading the signature throws this, every time.
        var signatureFailure: Error?
        /// The next mutation throws this (once).
        var nextFailure: Error?
        /// The mutations after that throw these, in order, once each.
        var failures: [Error] = []
        /// Runs on a mutation, after it is recorded: a test changes what the next list returns.
        var afterMutation: ((Call, LeoFakeChangesSource) -> Void)?
    }

    let inner: LeoFakeChangesSource
    private let lock = NSLock()
    private var git = Git()
    private var log: [Call] = []

    init(_ inner: LeoFakeChangesSource, configure: (inout Git) -> Void = { _ in }) {
        self.inner = inner
        configure(&git)
    }

    var calls: [Call] { lock.withLock { log } }
    func update(_ body: (inout Git) -> Void) { lock.withLock { body(&git) } }

    private func mutate(_ call: Call) throws {
        let (failure, after) = lock.withLock { () -> (Error?, ((Call, LeoFakeChangesSource) -> Void)?) in
            log.append(call)
            var failure = git.nextFailure
            git.nextFailure = nil
            if failure == nil, !git.failures.isEmpty { failure = git.failures.removeFirst() }
            return (failure, git.afterMutation)
        }
        if let failure { throw failure }
        after?(call, inner)
    }

    // MARK: LeoChangesSource

    func repositoryRoot() async throws -> String? { try await inner.repositoryRoot() }
    func workspacePrefix() async throws -> String { try await inner.workspacePrefix() }
    func probe(skipping: Set<String>) async throws -> LeoChangesProbe { try await inner.probe(skipping: skipping) }
    func changeList(_ scope: LeoDiffScope, hideWhitespace: Bool) async throws -> LeoChangeSet {
        try await inner.changeList(scope, hideWhitespace: hideWhitespace)
    }
    func fileDiffs(_ files: [LeoChangedFile], in set: LeoChangeSet, hideWhitespace: Bool, includeLarge: Bool) async throws -> [LeoChangedFile] {
        try await inner.fileDiffs(files, in: set, hideWhitespace: hideWhitespace, includeLarge: includeLarge)
    }
    func binarySize(of path: String) async -> UInt64? { await inner.binarySize(of: path) }
    func commits(from mergeBase: String) async throws -> [LeoGitCommit] { try await inner.commits(from: mergeBase) }
    func localBranches() async throws -> [String] { try await inner.localBranches() }
    func setBase(_ ref: String) async throws { try await inner.setBase(ref) }

    // MARK: LeoChangesGitActions

    func stage(patch: Data) async throws { try mutate(.stage(String(bytes: patch, encoding: .utf8) ?? "")) }
    func unstage(patch: Data) async throws { try mutate(.unstage(String(bytes: patch, encoding: .utf8) ?? "")) }
    func stageFiles(_ paths: [String]) async throws { try mutate(.stageFiles(paths)) }
    func unstageFiles(_ paths: [String]) async throws { try mutate(.unstageFiles(paths)) }
    func indexSignature() async throws -> String {
        let (signature, failure) = lock.withLock { (git.indexSignature, git.signatureFailure) }
        if let failure { throw failure }
        return signature
    }

    func commit(message: String, expectingIndex: String) async throws {
        let moved = lock.withLock { git.indexSignature != expectingIndex }
        if moved { throw LeoGitError.changedSinceShown }
        try mutate(.commit(message))
    }
    static let noFingerprint = LeoGitFingerprint(worktree: [:], index: [:])

    func discardPreview(_ file: LeoChangedFile, in set: LeoChangeSet) async throws -> LeoDiscardPreview {
        lock.withLock {
            let counts = git.previewCounts[file.path]
            return LeoDiscardPreview(
                fingerprint: git.fingerprints[file.path] ?? Self.noFingerprint, additions: counts?.additions ?? file.additions,
                deletions: counts?.deletions ?? file.deletions)
        }
    }

    /// Refused, as the workspace refuses it, when the file's fingerprint moved since the preview.
    func discard(path: String, oldPath: String?, expecting: LeoGitFingerprint) async throws {
        let moved = lock.withLock { (git.fingerprints[path] ?? Self.noFingerprint) != expecting }
        if moved { throw LeoGitError.changedSinceShown }
        try mutate(.discard(path, oldPath: oldPath))
    }

    func indexToWorktree(_ file: LeoChangedFile, isUntracked: Bool, in set: LeoChangeSet) async throws -> LeoFileDiff? {
        lock.withLock { git.indexDiffs[file.path] }
    }

    func headAndIndex(_ file: LeoFileDiff, in set: LeoChangeSet) async throws -> (head: LeoFileBlob, index: LeoFileBlob) {
        lock.withLock { (git.heads[file.path] ?? .absent, git.indexes[file.path] ?? .absent) }
    }

    func worktreeText(_ path: String) async throws -> String? { lock.withLock { git.worktrees[path] } }
}

enum LeoGitFixtures {
    /// `count` lines "line N", with the 1-based `edits` replaced.
    static func lines(_ count: Int, edits: [Int: String] = [:]) -> String {
        (1...count).map { (edits[$0] ?? "line \($0)") + "\n" }.joined()
    }

    static func hunks(_ old: String, _ new: String) -> [LeoHunk] {
        guard case .hunks(let hunks)? = try? LeoHunkBuilder.hunks(old: old, new: new) else { return [] }
        return hunks
    }

    static func diff(_ path: String, old: String, new: String, status: LeoFileChangeStatus = .modified, oldPath: String? = nil) -> LeoFileDiff {
        LeoFileDiff(
            path: path, oldPath: oldPath, status: status, similarity: nil, oldMode: "100644", newMode: "100644", isBinary: false,
            isSubmodule: false, hunks: hunks(old, new), isValidUTF8: true, oldBlob: nil, newBlob: nil)
    }

    /// An Uncommitted set with one loaded file per (path, HEAD text, worktree text).
    static func uncommitted(_ files: [(String, String, String)], head: LeoChangeHeadState = .branch("feat/reopen-tab")) -> LeoChangeSet {
        LeoChangeSet(
            scope: .uncommitted, base: "main", mergeBase: nil, head: head,
            files: files.map { LeoChangedFile(diff: diff($0.0, old: $0.1, new: $0.2), state: .loaded, additions: 1, deletions: 1) },
            capturedAt: Date(timeIntervalSince1970: 0))
    }

    /// A status probe that says each path is in `stages`.
    static func probe(_ stages: [String: LeoFileStageState], head: String = "h1", untracked: Set<String> = []) -> LeoChangesProbe {
        LeoChangesProbe(
            head: head, entries: stages.map { "\($0.key)|\($0.value)" }.sorted(), badges: stages.mapValues { _ in .modified },
            stages: stages, untracked: untracked)
    }
}

extension LeoChangesRig {
    /// A rig whose model reaches `git` for both reads and mutations, opened in the Uncommitted scope.
    static func uncommitted(_ git: LeoFakeGitSource, configure: @escaping (inout LeoChangesDependencies) -> Void = { _ in }) async -> LeoChangesRig {
        let rig = LeoChangesRig(git.inner) { dependencies in
            dependencies.source = { git }
            configure(&dependencies)
        }
        await rig.model.open()
        await rig.model.setScope(.uncommitted)
        await rig.model.settle()
        return rig
    }
}
