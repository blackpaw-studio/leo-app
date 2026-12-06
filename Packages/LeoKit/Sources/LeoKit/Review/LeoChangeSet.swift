import Foundation

/// Where HEAD points when the change set was captured.
public enum LeoChangeHeadState: Sendable, Equatable {
    case branch(String)
    /// A detached HEAD, with its abbreviated commit id.
    case detached(String)
    /// No commits yet: diffs run against the empty tree.
    case unborn
}

/// Why a scope shows something other than what was asked for.
public enum LeoChangeFallback: Sendable, Equatable {
    /// No merge-base with this base ref (unrelated history, shallow clone, missing base):
    /// All changes shows the uncommitted diff instead.
    case noCommonAncestor(base: String)
    /// No base branch could be found at all (no usable origin/HEAD, main or master).
    case noBaseBranch
}

public struct LeoChangedFile: Sendable, Equatable {
    public enum LoadState: Sendable, Equatable {
        /// In the list (status or numstat) but its hunks are not loaded yet.
        case listed
        case loaded
        /// Too large to load automatically; "Load anyway" loads it.
        case large
        case failed(String)
    }

    public let diff: LeoFileDiff
    public let state: LoadState
    /// Line counts from numstat; nil for binary files and rows that have none.
    public let additions: Int?
    public let deletions: Int?

    public init(diff: LeoFileDiff, state: LoadState, additions: Int?, deletions: Int?) {
        self.diff = diff
        self.state = state
        self.additions = additions
        self.deletions = deletions
    }

    public var path: String { diff.path }
}

public struct LeoChangeTotals: Sendable, Equatable {
    public let fileCount: Int
    public let additions: Int
    public let deletions: Int

    public init(fileCount: Int, additions: Int, deletions: Int) {
        self.fileCount = fileCount
        self.additions = additions
        self.deletions = deletions
    }

    /// Sums the numstat counts; files without counts (binary, not yet counted) add nothing.
    public init(files: [LeoChangedFile]) {
        self.init(
            fileCount: files.count,
            additions: files.reduce(0) { $0 + ($1.additions ?? 0) },
            deletions: files.reduce(0) { $0 + ($1.deletions ?? 0) })
    }
}

/// One captured review diff: what was compared, against what, and the files.
public struct LeoChangeSet: Sendable, Equatable {
    public let scope: LeoDiffScope
    /// The base ref name (`origin/main`, `main`), nil when none could be resolved.
    public let base: String?
    public let mergeBase: String?
    public let head: LeoChangeHeadState
    public let fallback: LeoChangeFallback?
    public let files: [LeoChangedFile]
    public let totals: LeoChangeTotals
    public let capturedAt: Date

    public init(
        scope: LeoDiffScope, base: String?, mergeBase: String?, head: LeoChangeHeadState,
        fallback: LeoChangeFallback? = nil, files: [LeoChangedFile], totals: LeoChangeTotals? = nil,
        capturedAt: Date
    ) {
        self.scope = scope
        self.base = base
        self.mergeBase = mergeBase
        self.head = head
        self.fallback = fallback
        self.files = files
        self.totals = totals ?? LeoChangeTotals(files: files)
        self.capturedAt = capturedAt
    }
}
