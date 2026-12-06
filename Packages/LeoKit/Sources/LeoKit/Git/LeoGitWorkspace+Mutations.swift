import CryptoKit
import Foundation

/// Mutating git commands. They run one at a time per workspace, and retry once when the agent
/// is holding `index.lock`. Paths that decoded lossily (non-UTF-8 names) are refused with
/// `.unaddressablePath` before any git process starts, since the text can't say which file was meant.
extension LeoGitWorkspace {
    /// Stages the hunks in `patch` (index ← patch).
    public func stage(patch: Data) async throws(LeoGitError) {
        try LeoGitPathText.requireAddressable(patch: patch)
        try await mutate { $0.apply(patch: patch, cached: true, reverse: false) }
    }

    /// Unstages the hunks in `patch` (the patch is the index change to take back out).
    public func unstage(patch: Data) async throws(LeoGitError) {
        try LeoGitPathText.requireAddressable(patch: patch)
        try await mutate { $0.apply(patch: patch, cached: true, reverse: true) }
    }

    public func stageFile(_ path: String) async throws(LeoGitError) {
        try LeoGitPathText.requireAddressable([path])
        try await mutate { $0.add(paths: [path]) }
    }

    /// Unstages a file. With no commits there is no HEAD to restore from, so the file is
    /// removed from the index instead.
    public func unstageFile(_ path: String) async throws(LeoGitError) {
        try LeoGitPathText.requireAddressable([path])
        let unborn = try await isHeadUnborn()
        try await mutate { unborn ? $0.removeFromIndex(paths: [path]) : $0.restoreStaged(paths: [path]) }
    }

    /// The most of a failed commit's output kept for the hook-failure sheet.
    public static let commitOutputTailLines = 200

    /// Stages whole files in one `git add` (a rename passes both names, so the old one's
    /// deletion goes in with the new one). Every path must be addressable, or nothing runs.
    public func stageFiles(_ paths: [String]) async throws(LeoGitError) {
        guard !paths.isEmpty else { return }
        try LeoGitPathText.requireAddressable(paths)
        try await mutate { $0.add(paths: paths) }
    }

    /// Unstages whole files in one command; with no commits, removes them from the index.
    public func unstageFiles(_ paths: [String]) async throws(LeoGitError) {
        guard !paths.isEmpty else { return }
        try LeoGitPathText.requireAddressable(paths)
        let unborn = try await isHeadUnborn()
        try await mutate { unborn ? $0.removeFromIndex(paths: paths) : $0.restoreStaged(paths: paths) }
    }

    /// Commits the index. The caller checks that the message isn't empty.
    /// A non-zero exit (a hook said no, nothing staged, no identity) throws `.commitFailed` with
    /// the tail of what git and its hooks printed, for the hook-failure sheet. With
    /// `expectingIndex` (an `indexSignature()` from when the user saw what would be committed),
    /// an index that has moved since is refused with `.changedSinceShown` and nothing is committed.
    public func commit(message: String, expectingIndex: String? = nil) async throws(LeoGitError) {
        try await serialized { () async throws(LeoGitError) in
            if let expectingIndex, try await indexSignature() != expectingIndex { throw .changedSinceShown }
            try await runMutation({ $0.commit(message: message) }, failure: Self.commitFailure)
        }
    }

    /// What a failed commit printed: stdout (hooks such as linters write there) then stderr
    /// (git's own "hook failed" line), cut to the last `commitOutputTailLines` lines.
    static func commitFailure(_ result: LeoCommandResult) -> LeoGitError {
        let combined = [String(lossyUTF8: result.stdout), result.stderr]
            .map { $0.trimmingCharacters(in: .newlines) }
            .filter { !$0.isEmpty }
            .joined(separator: "\n")
        let lines = combined.split(separator: "\n", omittingEmptySubsequences: false)
        return .commitFailed(status: result.status, output: lines.suffix(commitOutputTailLines).joined(separator: "\n"))
    }

    /// Throws away a file's staged and working-tree changes. Destructive. A tracked file is
    /// restored from HEAD; an untracked one is deleted through the workspace's file access
    /// (regular files only: a folder or symlink is refused and left alone). For a renamed file
    /// pass its `oldPath`: both names are restored, or the old one would stay deleted. With
    /// `expecting` (the `fingerprint(of:)` taken when the user was asked), a file whose bytes or
    /// index entries moved since is refused with `.changedSinceShown`: the user never saw those edits.
    public func discard(path: String, oldPath: String? = nil, expecting: LeoGitFingerprint? = nil) async throws(LeoGitError) {
        let paths = [oldPath, path].compactMap { $0 }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        try LeoGitPathText.requireAddressable(paths)
        // The checks and the delete are one mutation: nothing else changes the tree between them.
        try await serialized { () async throws(LeoGitError) in
            if let expecting, try await fingerprint(of: paths) != expecting { throw .changedSinceShown }
            if try await isUntracked(path) { return try await removeUntracked(path) }
            try await runMutation { $0.restoreToHead(paths: paths) }
        }
    }

    /// What git has for `paths` now (repo-relative): each one's working-tree blob id and index entries.
    public func fingerprint(of paths: [String]) async throws(LeoGitError) -> LeoGitFingerprint {
        try LeoGitPathText.requireAddressable(paths)
        let worktree = try await worktreeOIDs(of: paths)
        let listing = try await runGitChecked { $0.lsFilesStaged(paths: paths) }
        let index = Dictionary(grouping: Self.records(listing.stdout), by: \.path).mapValues { $0.map { $0.fields.joined(separator: " ") }.sorted() }
        return LeoGitFingerprint(worktree: worktree, index: index)
    }

    /// A digest of what a commit would record now: HEAD's id (or "unborn") and every staged change
    /// against it (against the empty tree before the first commit). Equal while neither HEAD nor
    /// anything staged has moved. Commit compares it to the one taken when the user saw
    /// "Commits N files…", so it never commits more, or onto another HEAD, than that said.
    public func indexSignature() async throws(LeoGitError) -> String {
        let head = try await runGit { $0.verify("HEAD") }
        let oid: String?
        switch head.status {
        case 0: oid = String(lossyUTF8: head.stdout).trimmingCharacters(in: .whitespacesAndNewlines)
        case 1: oid = nil  // unborn: no commits yet
        default: throw .failed(status: head.status, stderr: head.stderr)
        }
        let base: String
        if let oid { base = oid } else { base = try await emptyTree() }
        let staged = try await runGitChecked(revision: base) { $0.stagedRaw(against: base) }
        var digest = SHA256()
        digest.update(data: Data((oid.map { "head \($0)" } ?? "unborn").utf8))
        digest.update(data: Data([0]))
        digest.update(data: staged.stdout)
        return digest.finalize().map { String(format: "%02x", $0) }.joined()
    }

    // MARK: Serialization

    private func mutate(_ build: (LeoGitCommand) -> LeoCommand?) async throws(LeoGitError) {
        try await serialized { () async throws(LeoGitError) in try await runMutation(build) }
    }

    /// Runs `body` as the workspace's only mutation, waiting for any in flight.
    func serialized<T>(_ body: () async throws(LeoGitError) -> T) async throws(LeoGitError) -> T {
        await acquireMutationLock()
        defer { releaseMutationLock() }
        return try await body()
    }

    /// One mutating command, retried once when `index.lock` is held. Call it under `serialized`.
    /// A non-zero exit that isn't the lock becomes `failure(result)`.
    private func runMutation(
        _ build: (LeoGitCommand) -> LeoCommand?,
        failure: (LeoCommandResult) -> LeoGitError = { .failed(status: $0.status, stderr: $0.stderr) }
    ) async throws(LeoGitError) {
        var result = try await runGit(build)
        if result.status != 0, result.stderr.contains("index.lock") {
            await sleep(Self.lockRetryDelay)
            result = try await runGit(build)
            if result.status != 0, result.stderr.contains("index.lock") { throw .indexLocked }
        }
        guard result.status == 0 else { throw failure(result) }
    }

    private func acquireMutationLock() async {
        if !isMutating {
            isMutating = true
            return
        }
        await withCheckedContinuation { mutationWaiters.append($0) }
    }

    private func releaseMutationLock() {
        if mutationWaiters.isEmpty {
            isMutating = false
        } else {
            mutationWaiters.removeFirst().resume()  // the lock passes straight to the next caller
        }
    }
}
