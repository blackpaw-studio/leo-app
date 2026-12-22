import Foundation

/// One recorded turn as git sees it: the snapshot commits before and after it.
public struct LeoTurnRange: Sendable, Equatable, Hashable, Codable {
    public let seq: Int
    public let baseline: String
    public let end: String

    public init(seq: Int, baseline: String, end: String) {
        self.seq = seq
        self.baseline = baseline
        self.end = end
    }
}

/// What a review diffs.
public enum LeoDiffScope: Sendable, Equatable, Hashable {
    /// Merge-base of HEAD and the base ref, against the working tree.
    case allChanges
    /// HEAD against the working tree, including untracked files.
    case uncommitted
    /// One commit against its first parent.
    case commit(String)
    /// What one of the agent's turns changed, between its two snapshot commits.
    case turn(LeoTurnRange)
}
