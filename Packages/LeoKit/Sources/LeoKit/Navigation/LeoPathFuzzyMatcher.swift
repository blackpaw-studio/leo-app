import Foundation

/// Fuzzy path scoring for Quick Open (⌘P).
///
/// A query matches a path when its characters appear in order, ignoring case and
/// whitespace. The alignment is the best one (fzy-style dynamic programming), not
/// the first one found, scored by:
/// - bonuses for a match at a word start (after `/`, `-`, `_`, space, other
///   punctuation, `.`) or on a camelCase hump;
/// - a bonus for each character that continues a consecutive run;
/// - small penalties for gaps (leading, inner and trailing), so shorter names and
///   paths win ties;
/// - a nudge for matching an uppercase query letter exactly.
///
/// Quick Open is "by name, then path". When the whole query is a subsequence of the
/// file name, only the name is scored (plus extra credit for an exact stem or a name
/// prefix), and every such match outranks every path-only match: the ranking key is
/// (name matched, score), packed into one `Int`. Otherwise the whole path is scored,
/// so `docs/plans` works. A perfect folder match therefore loses to even a scattered
/// name match, as in VS Code.
///
/// Pure and deterministic: equal scores order by path. The recents (newest first) get
/// a boost only for the 10 most recent entries; it breaks near-ties within a tier and
/// never lifts a path-only match above a name match.
public enum LeoPathFuzzyMatcher {
    /// A scored match. Indices are UTF-16 offsets into the file name and into the
    /// folder (the path before its last `/`, without that slash).
    public struct Match: Equatable, Sendable {
        public let score: Int
        public let nameIndices: [Int]
        public let folderIndices: [Int]

        public init(score: Int, nameIndices: [Int], folderIndices: [Int]) {
            self.score = score
            self.nameIndices = nameIndices
            self.folderIndices = folderIndices
        }
    }

    public struct Ranked: Equatable, Sendable {
        public let path: String
        /// The match score plus the recency boost.
        public let score: Int
        /// Nil for an empty query.
        public let match: Match?
        public let isRecent: Bool

        public init(path: String, score: Int, match: Match?, isRecent: Bool) {
            self.path = path
            self.score = score
            self.match = match
            self.isRecent = isRecent
        }
    }

    /// Cancellation is checked this often.
    static let cancellationStride = 1_024
    /// The newest recent file gets `recencyTop`; each older one gets `recencyStep` less.
    static let recencyTop = 600
    static let recencyStep = 60
    /// Lists shorter than this are scanned in one chunk; larger ones in up to `maxChunks`.
    static let parallelThreshold = 20_000
    static let maxChunks = 6

    public static func score(query: String, path: String) -> Match? {
        guard var scorer = LeoPathScorer(query: query) else { return nil }
        return scorer.match(path)
    }

    /// The best `limit` paths for `query`, best first. Runs off the caller's actor and
    /// returns `[]` if the task is cancelled (a partial ranking would be misleading).
    ///
    /// An empty query lists `recents` that are in `paths` (newest first), then the
    /// first paths in their given order.
    @concurrent
    public static func rank(
        query: String, paths: [String], recents: [String] = [], limit: Int = 100
    ) async -> [Ranked] {
        guard limit > 0 else { return [] }
        var recentRank: [String: Int] = [:]
        for (index, path) in recents.enumerated() where recentRank[path] == nil {
            recentRank[path] = index
        }
        guard var scorer = LeoPathScorer(query: query) else {
            return emptyQueryList(paths: paths, recentRank: recentRank, limit: limit)
        }
        guard let best = await scan(paths, scorer: scorer, recentRank: recentRank, limit: limit) else { return [] }
        return best.map { item in
            Ranked(path: item.path, score: item.score, match: scorer.match(item.path), isRecent: item.isRecent)
        }
    }

    /// Big lists are scanned in a few chunks in parallel. The merge is deterministic:
    /// candidates are totally ordered by (score, path), so the chunking never shows.
    private static func scan(
        _ paths: [String], scorer: LeoPathScorer, recentRank: [String: Int], limit: Int
    ) async -> [LeoTopCandidates.Candidate]? {
        let chunks = paths.count < parallelThreshold ? 1 : min(ProcessInfo.processInfo.activeProcessorCount, maxChunks)
        let size = max((paths.count + chunks - 1) / chunks, 1)
        let merged = await withTaskGroup(of: [LeoTopCandidates.Candidate]?.self) { group in
            for start in stride(from: 0, to: paths.count, by: size) {
                let slice = paths[start..<min(start + size, paths.count)]
                group.addTask { scanChunk(slice, scorer: scorer, recentRank: recentRank, limit: limit) }
            }
            var merged = LeoTopCandidates(limit: limit)
            var isCancelled = false
            for await part in group {
                guard let part else { isCancelled = true; continue }
                part.forEach { merged.insert($0) }
            }
            return isCancelled ? nil : merged.items
        }
        return Task.isCancelled ? nil : merged
    }

    /// Nil when cancelled.
    private static func scanChunk(
        _ paths: ArraySlice<String>, scorer start: LeoPathScorer, recentRank: [String: Int], limit: Int
    ) -> [LeoTopCandidates.Candidate]? {
        var scorer = start
        var best = LeoTopCandidates(limit: limit)
        for (offset, path) in paths.enumerated() {
            if offset % cancellationStride == 0, Task.isCancelled { return nil }
            guard let raw = scorer.score(path) else { continue }
            let rank = recentRank[path]
            let boost = rank.map { max(0, recencyTop - recencyStep * $0) } ?? 0
            best.insert(.init(path: path, score: raw + boost, isRecent: rank != nil))
        }
        return best.items
    }

    private static func emptyQueryList(paths: [String], recentRank: [String: Int], limit: Int) -> [Ranked] {
        var recentsFound = Set<String>()
        var rest: [String] = []
        for path in paths {
            if recentRank[path] != nil {
                recentsFound.insert(path)
            } else if rest.count < limit {
                rest.append(path)
            }
            if rest.count == limit, recentsFound.count == recentRank.count { break }
        }
        let recent = recentsFound.sorted { recentRank[$0]! < recentRank[$1]! }
        return (recent + rest).prefix(limit).map {
            Ranked(path: $0, score: 0, match: nil, isRecent: recentRank[$0] != nil)
        }
    }
}

/// The best `limit` candidates so far, best first. Ties break on path, so the result
/// does not depend on the order paths arrive in.
struct LeoTopCandidates {
    struct Candidate {
        let path: String
        let score: Int
        let isRecent: Bool
    }

    let limit: Int
    private(set) var items: [Candidate] = []

    init(limit: Int) { self.limit = limit }

    private static func isBetter(_ lhs: Candidate, than rhs: Candidate) -> Bool {
        lhs.score != rhs.score ? lhs.score > rhs.score : lhs.path < rhs.path
    }

    mutating func insert(_ candidate: Candidate) {
        if items.count == limit, let worst = items.last, !Self.isBetter(candidate, than: worst) { return }
        var low = 0
        var high = items.count
        while low < high {
            let mid = (low + high) / 2
            if Self.isBetter(items[mid], than: candidate) { low = mid + 1 } else { high = mid }
        }
        items.insert(candidate, at: low)
        if items.count > limit { items.removeLast() }
    }
}
