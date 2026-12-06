import Foundation

/// What a review diffs. `.lastTurn` is reserved for a later phase and is not a case yet.
public enum LeoDiffScope: Sendable, Equatable, Hashable {
    /// Merge-base of HEAD and the base ref, against the working tree.
    case allChanges
    /// HEAD against the working tree, including untracked files.
    case uncommitted
    /// One commit against its first parent.
    case commit(String)
}
