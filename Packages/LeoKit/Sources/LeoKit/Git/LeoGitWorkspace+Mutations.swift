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

    /// Commits the index. The caller checks that the message isn't empty.
    public func commit(message: String) async throws(LeoGitError) {
        try await mutate { $0.commit(message: message) }
    }

    /// Throws away a file's staged and working-tree changes. Destructive. A tracked file is
    /// restored from HEAD; an untracked one is deleted through the workspace's file access
    /// (regular files only: a folder or symlink is refused and left alone). For a renamed file
    /// pass its `oldPath`: both names are restored, or the old one would stay deleted.
    public func discard(path: String, oldPath: String? = nil) async throws(LeoGitError) {
        let paths = [oldPath, path].compactMap { $0 }.reduce(into: [String]()) { if !$0.contains($1) { $0.append($1) } }
        try LeoGitPathText.requireAddressable(paths)
        // The status check and the delete are one mutation: nothing else changes the tree between them.
        try await serialized { () async throws(LeoGitError) -> Void in
            if try await isUntracked(path) { return try await removeUntracked(path) }
            try await runMutation { $0.restoreToHead(paths: paths) }
        }
    }

    // MARK: Serialization

    private func mutate(_ build: (LeoGitCommand) -> LeoCommand?) async throws(LeoGitError) {
        try await serialized { () async throws(LeoGitError) -> Void in try await runMutation(build) }
    }

    /// Runs `body` as the workspace's only mutation, waiting for any in flight.
    func serialized<T>(_ body: () async throws(LeoGitError) -> T) async throws(LeoGitError) -> T {
        await acquireMutationLock()
        defer { releaseMutationLock() }
        return try await body()
    }

    /// One mutating command, retried once when `index.lock` is held. Call it under `serialized`.
    private func runMutation(_ build: (LeoGitCommand) -> LeoCommand?) async throws(LeoGitError) {
        var result = try await runGit(build)
        if result.status != 0, result.stderr.contains("index.lock") {
            await sleep(Self.lockRetryDelay)
            result = try await runGit(build)
            if result.status != 0, result.stderr.contains("index.lock") { throw .indexLocked }
        }
        guard result.status == 0 else { throw .failed(status: result.status, stderr: result.stderr) }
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
