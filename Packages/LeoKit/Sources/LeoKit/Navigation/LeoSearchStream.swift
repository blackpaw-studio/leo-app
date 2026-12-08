import Foundation

/// Which tool answered a project search.
public enum LeoSearchEngine: Sendable, Equatable {
    case ripgrep
    case gitGrep
}

/// Which cap stopped a search: the file cap, or the cap on result rows (matching lines, not
/// occurrences).
public enum LeoSearchCapKind: Sendable, Equatable {
    case files
    case rows
}

/// How a streamed search ended, for the footer and the truncation message.
public struct LeoSearchSummary: Sendable, Equatable {
    public let engine: LeoSearchEngine
    /// Files searched, from rg's summary; nil for git grep, or when the search stopped at a cap
    /// before rg could report it.
    public let searchedFiles: Int?
    /// From the injected clock, start to end.
    public let elapsed: Duration
    /// True when the search stopped at `LeoSearchQuery.maxMatches` or `.maxFiles`.
    public let isTruncated: Bool
    /// The cap that stopped the search; nil when it ran to the end. A truncated summary without
    /// one (built by a caller that doesn't know) is read as the row cap.
    public let cap: LeoSearchCapKind?

    public init(engine: LeoSearchEngine, searchedFiles: Int?, elapsed: Duration, isTruncated: Bool, cap: LeoSearchCapKind? = nil) {
        self.cap = cap ?? (isTruncated ? .rows : nil)
        self.engine = engine
        self.searchedFiles = searchedFiles
        self.elapsed = elapsed
        self.isTruncated = isTruncated
    }
}

/// One step of a streamed search: each file as it completes, then one `.finished`.
public enum LeoSearchUpdate: Sendable, Equatable {
    case file(LeoSearchFileResult)
    case finished(LeoSearchSummary)
}

/// The search caps, applied file by file: what of each file to publish, and when to stop.
struct LeoSearchCap {
    private(set) var fileCount = 0
    private(set) var matchCount = 0
    /// Set once a file was cut or refused: the search should stop.
    private(set) var isTruncated = false
    /// Which cap set `isTruncated`.
    private(set) var stoppedAt: LeoSearchCapKind?

    /// `file`, cut to the matches that still fit, or nil once the caps are reached.
    mutating func admit(_ file: LeoSearchFileResult) -> LeoSearchFileResult? {
        guard !isTruncated else { return nil }
        if fileCount >= LeoSearchQuery.maxFiles { return stop(.files) }
        if matchCount >= LeoSearchQuery.maxMatches { return stop(.rows) }
        fileCount += 1
        let room = LeoSearchQuery.maxMatches - matchCount
        guard file.matches.count > room else {
            matchCount += file.matches.count
            return file
        }
        isTruncated = true
        stoppedAt = .rows
        matchCount += room
        return LeoSearchFileResult(path: file.path, pathIsLossy: file.pathIsLossy, matches: Array(file.matches.prefix(room)))
    }

    private mutating func stop(_ kind: LeoSearchCapKind) -> LeoSearchFileResult? {
        isTruncated = true
        stoppedAt = kind
        return nil
    }
}
