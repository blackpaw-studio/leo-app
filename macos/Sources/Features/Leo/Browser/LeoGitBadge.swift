import LeoKit

/// A file's git status as the Files navigator shows it: one letter after its name.
enum LeoGitBadge: Equatable, Sendable {
    case modified, added, deleted, renamed, untracked

    var letter: String {
        switch self {
        case .modified: "M"
        case .added: "A"
        case .deleted: "D"
        case .renamed: "R"
        case .untracked: "?"
        }
    }

    /// What VoiceOver says instead of the letter.
    var accessibilityName: String {
        switch self {
        case .modified: "modified"
        case .added: "added"
        case .deleted: "deleted"
        case .renamed: "renamed"
        case .untracked: "untracked"
        }
    }

    /// The badge for a `git status` entry; nil for one that shows nothing (ignored). A deletion
    /// outranks a rename, which outranks an addition, which outranks a modification, so a file
    /// added and then edited reads A, and one staged for deletion reads D.
    init?(entry: LeoGitStatusEntry) {
        switch entry.kind {
        case .ignored: return nil
        case .untracked: self = .untracked
        case .renamed: self = .renamed
        case .unmerged: self = .modified
        case .ordinary:
            let states = [entry.index, entry.worktree]
            if states.contains("D") {
                self = .deleted
            } else if states.contains("R") {
                self = .renamed
            } else if states.contains("A") {
                self = .added
            } else {
                self = .modified
            }
        }
    }
}
