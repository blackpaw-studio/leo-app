import Combine
import Foundation
import LeoKit

/// What a cheap `git status` says: where HEAD is and one line per changed entry, plus the blob id
/// of each file's current bytes (a second edit leaves the status line as it was). Two equal probes
/// mean there is nothing new to list.
struct LeoChangesProbe: Equatable, Sendable {
    var head: String?
    var entries: [String]
    /// Repo-relative path to the id of what is on disk now; only files the probe hashed.
    var oids: [String: String] = [:]
    /// Repo-relative path to its git status letter, for the Files navigator and the row dots.
    var badges: [String: LeoGitBadge] = [:]
    /// Repo-relative path to how much of it is staged (the Uncommitted rows' checkboxes).
    var stages: [String: LeoFileStageState] = [:]
    /// The modes git status reports per path: an Unstage patch that recreates or deletes an index entry needs them.
    var modes: [String: LeoGitFileModes] = [:]
    /// Untracked paths: their index → worktree diff is synthesized, not git's.
    var untracked: Set<String> = []

    /// The files whose bytes differ from what `earlier` saw (or that it hadn't hashed).
    func pathsWhoseBytesMoved(since earlier: LeoChangesProbe?) -> Set<String> {
        guard let earlier else { return [] }
        return Set(oids.filter { earlier.oids[$0.key] != $0.value }.keys)
    }
}

/// Git for one row's review, as the model needs it. `LeoGitWorkspace` is the real one; tests script
/// their own. Every method throws what the workspace throws (`LeoGitError`).
protocol LeoChangesSource: Sendable {
    /// The repository root, nil when the folder is not a usable repository.
    func repositoryRoot() async throws -> String?
    /// Where the row's folder sits inside the repository: empty at the top, else a path ending in a slash.
    func workspacePrefix() async throws -> String
    /// `skipping` names files already known to be large, which the probe leaves unhashed.
    func probe(skipping: Set<String>) async throws -> LeoChangesProbe
    func changeList(_ scope: LeoDiffScope, hideWhitespace: Bool) async throws -> LeoChangeSet
    func fileDiffs(_ files: [LeoChangedFile], in set: LeoChangeSet, hideWhitespace: Bool, includeLarge: Bool) async throws -> [LeoChangedFile]
    /// A file's size on disk, for a binary's Viewed key; nil when it can't be read.
    func binarySize(of path: String) async -> UInt64?
    /// A binary file's size on each side it has (the "12 KB → 14 KB" row and the Viewed key).
    func binarySizes(of file: LeoChangedFile, in set: LeoChangeSet) async -> LeoBinarySizes
    /// The commits in `mergeBase..HEAD`, newest first, for the scope menu's Commit submenu.
    func commits(from mergeBase: String) async throws -> [LeoGitCommit]
    func localBranches() async throws -> [String]
    /// Makes `ref` the base All changes compares against.
    func setBase(_ ref: String) async throws
}

extension LeoChangesSource {
    /// A source with only disk sizes knows the new side.
    func binarySizes(of file: LeoChangedFile, in set: LeoChangeSet) async -> LeoBinarySizes {
        LeoBinarySizes(old: nil, new: await binarySize(of: file.path))
    }
}

/// One agent's turn routes on its daemon (`turn_snapshots`).
struct LeoAgentTurns: Sendable {
    let client: any LeoTurnSnapshotsClient
    let agent: String

    func list() async throws -> LeoTurnList { try await client.turns(agent: agent) }
    @discardableResult
    func undo(_ seq: Int) async throws -> LeoTurnSnapshot { try await client.undoTurn(agent: agent, seq: seq) }
    @discardableResult
    func redo(_ seq: Int) async throws -> LeoTurnSnapshot { try await client.redoTurn(agent: agent, seq: seq) }
}

/// Everything a row's `LeoChangesModel` takes from outside, so a test can drive it with a fake
/// source, a fake clock and its own streams.
struct LeoChangesDependencies {
    /// How often the status poll runs while Changes is visible and the agent is Working.
    static let pollInterval: Duration = .seconds(3)
    /// How often the cache's age is redrawn while the machine is offline.
    static let ageInterval: Duration = .seconds(60)

    /// The agent's machine, for deciding which saves belong to this row.
    var host: LeoHostID
    /// The row's git; nil while its machine has no runner.
    var source: @MainActor () -> (any LeoChangesSource)?
    /// The review shared by every window on this agent.
    var session: LeoReviewSession
    /// The clock the poll waits on.
    var sleep: @Sendable (Duration) async throws -> Void
    /// Whether the agent is Working, as it changes (from the attention feed).
    var agentWorking: AnyPublisher<Bool, Never>
    /// Every save in this row's document store.
    var documentSaves: AnyPublisher<LeoEditorFileID, Never>
    /// Whether the file's buffer has unsaved edits (Stage and Unstage would take the disk, not what is shown).
    var isDirty: @MainActor (LeoEditorFileID) -> Bool = { _ in false }
    /// The paths under a repository root with unsaved edits, however their tabs were opened: Undo Turn
    /// and Redo would write over them.
    var unsavedPaths: @MainActor (String) async -> Set<String> = { _ in [] }
    /// The row's turn routes; nil while its daemon records no turns.
    var turns: @MainActor () -> LeoAgentTurns? = { nil }
    /// Git at a turn's root: the list's `root`, else (nil) the agent's workspace. Never the Files
    /// browser's root: another worktree holds the same commits but other working files.
    var turnSource: @MainActor (_ root: String?) -> (any LeoChangesSource)? = { _ in nil }
    /// The agent's recorded turns may have changed.
    var turnChanges: AnyPublisher<Void, Never> = Empty().eraseToAnyPublisher()
    /// Called when the model stops: releases what `source` built.
    var teardown: @MainActor () -> Void = {}
    /// Whether the agent's machine is connected, as it changes. Nothing to say: always connected.
    var connection: AnyPublisher<Bool, Never> = Just(true).eraseToAnyPublisher()
    /// Whether the row has a folder to ask git about (an agent that hasn't reported a workspace has none).
    var hasWorkspace: @MainActor () -> Bool = { true }
    /// The row's own folder, as it changes (an agent reports its workspace after it first shows, and can move). With
    /// the row on screen, the model reads as soon as there is one, so the toolbar's totals don't wait for Files to
    /// open; a different folder is a different tree, so what was found about the old one is dropped. Nothing to
    /// say: no folder.
    var workspace: AnyPublisher<String?, Never> = Just(nil).eraseToAnyPublisher()
    /// How many files' diffs one git call fetches.
    var batchFiles = LeoChangesLoad.batchFiles
    /// The clock the cache's age reads.
    var now: @Sendable () -> Date = { Date() }
}

/// `LeoChangesSource` over a `LeoGitWorkspace` and the file access its untracked reads share.
struct LeoGitChangesSource: LeoChangesSource {
    let workspace: LeoGitWorkspace
    let files: any LeoFileAccess
    /// Called when a command couldn't run at all (the connection is gone), so the owner builds a fresh runner.
    let onTransportFailure: @Sendable () -> Void

    func repositoryRoot() async throws -> String? {
        try await guarded {
            if case .repository(let root) = try await workspace.repository() { return root }
            return nil
        }
    }

    func workspacePrefix() async throws -> String {
        try await guarded { try await workspace.workspacePrefix() }
    }

    func probe(skipping: Set<String>) async throws -> LeoChangesProbe {
        try await guarded {
            let status = try await workspace.status()
            let head: String? = if case .commit(let sha) = status.branch.oid { sha } else { nil }
            let entries = status.entries.map { entry in
                "\(entry.kind)|\(entry.index)\(entry.worktree)|\(entry.path)|\(entry.headOID ?? "")|\(entry.indexOID ?? "")"
            }
            let oids = try await workspace.worktreeOIDs(of: Self.pathsToHash(status.entries, skipping: skipping))
            let badges = Dictionary(status.entries.compactMap { entry in LeoGitBadge(entry: entry).map { (entry.path, $0) } }, uniquingKeysWith: { first, _ in first })
            let tracked = status.entries.filter { $0.kind != .untracked && $0.kind != .ignored }
            let stages = Dictionary(
                tracked.map { ($0.path, LeoFileStageState(index: $0.index, worktree: $0.worktree)) }, uniquingKeysWith: { first, _ in first })
            let modes = Dictionary(tracked.compactMap { entry in entry.modes.map { (entry.path, $0) } }, uniquingKeysWith: { first, _ in first })
            let untracked = Set(status.entries.filter { $0.kind == .untracked }.map(\.path))
            return LeoChangesProbe(
                head: head, entries: entries, oids: oids, badges: badges,
                stages: stages.merging(untracked.map { ($0, .unstaged) }) { first, _ in first }, modes: modes, untracked: untracked)
        }
    }

    /// The entries whose bytes can have changed without their status line doing so: a file that
    /// is on disk and differs from the index (or is untracked). Not deleted or ignored ones,
    /// submodules (a directory), names that aren't valid UTF-8, or files already known to be large.
    static func pathsToHash(_ entries: [LeoGitStatusEntry], skipping: Set<String>) -> [String] {
        entries.filter { entry in
            guard entry.submodule == nil, !entry.pathIsLossy, !skipping.contains(entry.path) else { return false }
            switch entry.kind {
            case .untracked: return true
            case .ignored: return false
            case .ordinary, .renamed, .unmerged: return entry.worktree != "." && entry.worktree != "D"
            }
        }.map(\.path)
    }

    func changeList(_ scope: LeoDiffScope, hideWhitespace: Bool) async throws -> LeoChangeSet {
        try await guarded { try await workspace.changeList(in: scope, hideWhitespace: hideWhitespace) }
    }

    func fileDiffs(_ files: [LeoChangedFile], in set: LeoChangeSet, hideWhitespace: Bool, includeLarge: Bool) async throws -> [LeoChangedFile] {
        try await guarded {
            try await workspace.fileDiffs(files, in: set, hideWhitespace: hideWhitespace, includeLarge: includeLarge)
        }
    }

    func commits(from mergeBase: String) async throws -> [LeoGitCommit] {
        try await guarded { try await workspace.commits(from: mergeBase) }
    }

    func localBranches() async throws -> [String] {
        try await guarded { try await workspace.localBranches() }
    }

    func setBase(_ ref: String) async throws {
        try await guarded { try await workspace.setBaseRef(ref) }
    }

    func binarySizes(of file: LeoChangedFile, in set: LeoChangeSet) async -> LeoBinarySizes {
        let git = await workspace.binarySizes(of: file.path, oldPath: file.diff.oldPath, in: set)
        // A commit's or turn's new side is in git; every other scope's is the file on disk (a deleted file has none).
        switch set.scope {
        case .commit, .turn: return git
        case .allChanges, .uncommitted: break
        }
        return LeoBinarySizes(old: git.old, new: file.diff.status == .deleted ? nil : await binarySize(of: file.path))
    }

    func binarySize(of path: String) async -> UInt64? {
        guard case .repository(let root)? = try? await workspace.repository(),
            let stat = try? await files.stat(root + "/" + path)
        else { return nil }
        return stat.size
    }

    /// Runs a git call; one that couldn't run at all tells the owner to build a fresh runner.
    func guarded<T>(_ body: () async throws -> T) async throws -> T {
        do { return try await body() } catch let error as LeoGitError {
            // A command that was cancelled was overtaken by a newer load: nothing is wrong with the
            // connection, and replacing the source would close the access that load uses.
            if case .command(let failure) = error, failure != .cancelled { onTransportFailure() }
            throw error
        }
    }
}

/// Builds and keeps a row's git workspace and its file access, and replaces them when a command
/// couldn't run (the connection behind them is gone) or the row's folder moved. It closes the file
/// access it replaces.
@MainActor final class LeoChangesSourceProvider {
    typealias Scope = @MainActor () -> (host: LeoHostID, directory: String)?
    /// A workspace for `directory` on `host` with its own file access (untracked reads and removal go through it).
    typealias Make = @MainActor (LeoHostID, String) -> (workspace: LeoGitWorkspace, files: any LeoFileAccess)?

    private let scope: Scope
    private let make: Make
    private var current: (key: String, source: LeoGitChangesSource)?

    init(scope: @escaping Scope, make: @escaping Make) {
        self.scope = scope
        self.make = make
    }

    func source() -> (any LeoChangesSource)? {
        guard let scope = scope() else { return nil }
        let key = "\(scope.host.displayName)\u{0}\(scope.directory)"
        if let current, current.key == key { return current.source }
        invalidate()
        guard let made = make(scope.host, scope.directory) else { return nil }
        let source = LeoGitChangesSource(
            workspace: made.workspace, files: made.files,
            onTransportFailure: { [weak self] in Task { @MainActor in self?.invalidate() } })
        current = (key, source)
        return source
    }

    func invalidate() {
        guard let old = current else { return }
        current = nil
        Task { await old.source.files.close() }
    }
}
