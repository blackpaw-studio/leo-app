import Foundation

/// How much of a file's uncommitted change is in the index: the Uncommitted scope's tri-state
/// row checkbox.
public enum LeoFileStageState: Sendable, Equatable {
    case staged, unstaged, partly

    /// What clicking the checkbox does.
    public enum Toggle: Sendable, Equatable { case stage, unstage }

    /// From the file's hunks (HEAD → worktree), once they are classified. A file with no hunks
    /// (binary, mode-only) says nothing: nil.
    public init?(hunks: [LeoHunkStageState]) {
        guard !hunks.isEmpty else { return nil }
        if hunks.allSatisfy({ $0 == .staged }) {
            self = .staged
        } else if hunks.allSatisfy({ $0 == .unstaged }) {
            self = .unstaged
        } else {
            self = .partly
        }
    }

    /// From `git status --porcelain=v2`'s `XY`: X is the index against HEAD, Y the worktree
    /// against the index ("." when unchanged; "?" for an untracked file, which nothing staged).
    public init(index: Character, worktree: Character) {
        let indexChanged = index != "." && index != "?" && index != "!"
        let worktreeChanged = worktree != "."
        switch (indexChanged, worktreeChanged) {
        case (true, false): self = .staged
        case (true, true): self = .partly
        case (false, _): self = .unstaged
        }
    }

    /// The line under a partly staged row: "2 of 3 hunks staged", or "Partly staged" while the
    /// counts aren't known (or don't say more, as with one hunk part-staged). Nil otherwise.
    public func subtitle(stagedHunks: Int?, of total: Int?) -> String? {
        guard self == .partly else { return nil }
        guard let stagedHunks, let total, total > 1, stagedHunks > 0, stagedHunks < total else { return "Partly staged" }
        return "\(stagedHunks) of \(total) hunks staged"
    }

    /// Unstaged and partly staged files stage the rest; a staged one unstages.
    public var toggleAction: Toggle { self == .staged ? .unstage : .stage }
}
