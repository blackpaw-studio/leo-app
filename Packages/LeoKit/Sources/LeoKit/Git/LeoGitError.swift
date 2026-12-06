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
    case parse(LeoGitParseError)
    /// A revision, sha or branch name that can't be passed to git safely.
    case invalidRevision(String)
}

/// What a workspace folder is, as far as git is concerned.
public enum LeoGitRepoState: Sendable, Equatable {
    case repository(root: String)
    case notARepository
    case unsafe
    case gitMissing
    case gitTooOld(LeoGitVersion)
}

public struct LeoFileList: Sendable, Equatable {
    public let paths: [String]
    /// True when the listing stopped at `LeoGitWorkspace.fileLimit`.
    public let isTruncated: Bool
}

public struct LeoSearchResults: Sendable, Equatable {
    public let files: [LeoSearchFileResult]
    /// True when the search stopped at `LeoSearchQuery.maxMatches` or `.maxFiles`.
    public let isTruncated: Bool
}
