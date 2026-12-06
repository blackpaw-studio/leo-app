/// What git has for some files right now: each one's working-tree blob id (a file that is gone
/// has none) and its index entries. A destructive action records it when it shows the user what
/// it will do, and refuses to run when it no longer matches.
public struct LeoGitFingerprint: Sendable, Equatable {
    /// Repo-relative path to the blob id of its bytes on disk; a missing path isn't on disk.
    public let worktree: [String: String]
    /// Repo-relative path to its index entries (`<mode> <oid> <stage>`, one per stage).
    public let index: [String: [String]]

    public init(worktree: [String: String], index: [String: [String]]) {
        self.worktree = worktree
        self.index = index
    }
}
