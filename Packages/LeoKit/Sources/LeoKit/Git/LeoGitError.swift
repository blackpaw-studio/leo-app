import Foundation

/// Why a `LeoGitWorkspace` operation failed.
public enum LeoGitError: Error, Equatable, Sendable {
    /// The runner couldn't run the command (disconnected, timed out, tool missing, …).
    case command(LeoCommandError)
    case notARepository
    /// git refused the folder (`safe.directory`: it is owned by someone else).
    case unsafeRepository
    case gitMissing
    case gitTooOld(LeoGitVersion)
    /// `index.lock` stayed held after the one retry.
    case indexLocked
    /// git ran and exited non-zero.
    case failed(status: Int32, stderr: String)
    /// `git commit` exited non-zero (usually a hook): the tail of what it printed, stdout then
    /// stderr, at most `LeoGitWorkspace.commitOutputTailLines` lines.
    case commitFailed(status: Int32, output: String)
    case parse(LeoGitParseError)
    /// A revision, sha or branch name that can't be passed to git safely.
    case invalidRevision(String)
    /// A path that decoded lossily (it contains U+FFFD) and so can't be handed back to git
    /// without risking a different file than the one meant.
    case unaddressablePath(String)
    /// What a mutation was told to expect (a file's fingerprint, the index's signature) moved
    /// before it ran: the user confirmed something other than what is there now. Nothing ran.
    case changedSinceShown
}

/// What a workspace folder is, as far as git is concerned.
public enum LeoGitRepoState: Sendable, Equatable {
    case repository(root: String)
    case notARepository
    case unsafe
    case gitMissing
    case gitTooOld(LeoGitVersion)
}

/// What `LeoGitWorkspace.listFiles` lists inside a repository.
public enum LeoFileListScope: Sendable, Equatable {
    /// Everything in the repository, as repo-root-relative paths.
    case repository
    /// Only the workspace folder and below, as paths relative to that folder.
    case workspace
}

public struct LeoFileList: Sendable, Equatable {
    public let paths: [String]
    /// True when the listing stopped at `LeoGitWorkspace.fileLimit`.
    public let isTruncated: Bool
    /// Entries of `paths` whose names weren't valid UTF-8, decoded lossily: listed, but never
    /// to be opened or rewritten.
    public let lossyPaths: Set<String>

    public init(paths: [String], isTruncated: Bool, lossyPaths: Set<String> = []) {
        self.paths = paths
        self.isTruncated = isTruncated
        self.lossyPaths = lossyPaths
    }
}

public struct LeoSearchResults: Sendable, Equatable {
    public let files: [LeoSearchFileResult]
    /// True when the search stopped at `LeoSearchQuery.maxMatches` or `.maxFiles`.
    public let isTruncated: Bool
}
