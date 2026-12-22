import Foundation
import LeoKit

/// The scope card: what the diff is, in two lines. A fallback shows what was really diffed, never
/// "vs " with nothing after it.
struct LeoScopeCardModel: Equatable {
    let title: String
    let subtitle: String

    init(scope: LeoDiffScope, set: LeoChangeSet?) {
        if let fallback = set?.fallback, scope == .allChanges {
            title = "Uncommitted"
            subtitle = Self.fallbackText(fallback)
            return
        }
        switch scope {
        case .allChanges:
            title = "All changes"
            subtitle = Self.rangeText(set)
        case .uncommitted:
            title = "Uncommitted"
            subtitle = Self.uncommittedText(set)
        case .commit(let sha):
            title = "Commit \(Self.short(sha))"
            subtitle = ""
        case .turn(let range):
            title = "Turn \(range.seq)"
            subtitle = ""
        }
    }

    static func short(_ sha: String) -> String { String(sha.prefix(7)) }

    static func fallbackText(_ fallback: LeoChangeFallback) -> String {
        switch fallback {
        case .noCommonAncestor(let base): "No common ancestor with \(base), showing uncommitted changes"
        case .noBaseBranch: "No base branch found, showing uncommitted changes"
        }
    }

    /// "main…feat/reopen-tab + uncommitted"; a detached HEAD shows its short commit, an unborn one says so.
    static func headName(_ head: LeoChangeHeadState) -> String? {
        switch head {
        case .branch(let name): name
        case .detached(let sha): short(sha)
        case .unborn: nil
        }
    }

    /// "feat/reopen-tab · 4 files"; "Staged and unstaged" while no set is loaded or HEAD has no name.
    private static func uncommittedText(_ set: LeoChangeSet?) -> String {
        guard let set, set.scope == .uncommitted, let head = headName(set.head) else { return "Staged and unstaged" }
        let count = set.files.count
        return "\(head) \u{00B7} \(count) \(count == 1 ? "file" : "files")"
    }

    private static func rangeText(_ set: LeoChangeSet?) -> String {
        guard let set else { return "" }
        guard let base = set.base else { return "Uncommitted changes" }
        guard let head = headName(set.head) else { return "No commits yet" }
        return "\(base)\u{2026}\(head) + uncommitted"
    }
}

/// The Compare menu, as data: the two scopes, the branch's commits, Compare with…, the agent's
/// recent turns, and the two toggles.
struct LeoScopeMenuModel: Equatable {
    struct Input {
        var scope: LeoDiffScope
        var set: LeoChangeSet?
        /// File counts for the two scopes, as far as they're known.
        var allChangesCount: Int?
        var uncommittedCount: Int?
        var commits: [LeoGitCommit]
        var branches: [String]
        var hideWhitespace: Bool
        var collapsesUnchanged: Bool
        /// The merge-base and base the last All changes load found; the shown set has neither outside that scope.
        var mergeBase: String?
        var base: String?
        /// The agent's recorded turns, newest first; nil while its daemon records none.
        var turns: LeoTurnList?
    }

    struct Entry: Equatable {
        var title: String
        var subtitle: String
        var isSelected = false
    }

    struct TurnEntry: Equatable {
        /// What choosing it shows; nil while the turn is running (there is no end to diff yet).
        let range: LeoTurnRange?
        /// The prompt on one line, else "Turn N".
        let title: String
        let time: Date?
        /// "Undone" or "Running"; nil otherwise.
        let status: String?
        let isSelected: Bool
        var isEnabled: Bool { range != nil }
    }

    static let maxTurns = 10
    /// A longer prompt is cut, so one turn can't make the menu as wide as the screen.
    static let maxTurnTitle = 60

    struct CommitEntry: Equatable {
        let sha: String
        let shortSha: String
        let subject: String
        let author: String
        let authorTime: Date
        let isSelected: Bool
    }

    struct BranchEntry: Equatable {
        let name: String
        /// The base All changes compares against now.
        let isCurrentBase: Bool
        /// The branch HEAD is on can't be its own base.
        let isEnabled: Bool
    }

    let allChanges: Entry
    let uncommitted: Entry
    /// Empty hides the section.
    let turns: [TurnEntry]
    /// In the order `commits(from:)` gives them: newest first by branch, not by author date (a rebase keeps old author dates).
    let commits: [CommitEntry]
    /// Commits need a merge-base to list `mergeBase..HEAD`.
    let commitsEnabled: Bool
    let commitsHeader: String
    let branches: [BranchEntry]
    let compareEnabled: Bool
    let hideWhitespace: Bool
    let collapsesUnchanged: Bool

    init(_ input: Input) {
        let set = input.set
        let fallback = set?.fallback
        let scope = input.scope
        let shownScope: LeoDiffScope = fallback == nil ? scope : .uncommitted

        func counted(_ text: String, _ count: Int?) -> String {
            guard let count else { return text }
            return "\(text) \u{00B7} \(count) \(count == 1 ? "file" : "files")"
        }

        // Outside All changes the set carries neither; the model keeps what the last All changes load found.
        let base = input.base ?? set?.base
        let allSubtitle: String
        if let fallback {
            allSubtitle = LeoScopeCardModel.fallbackText(fallback)
        } else {
            allSubtitle = counted(base.map { "Branch vs \($0), plus uncommitted" } ?? "Branch, plus uncommitted", input.allChangesCount)
        }
        allChanges = Entry(title: "All changes", subtitle: allSubtitle, isSelected: shownScope == .allChanges)
        uncommitted = Entry(
            title: "Uncommitted", subtitle: counted("Staged and unstaged", input.uncommittedCount), isSelected: shownScope == .uncommitted)
        turns = Self.turnEntries(input.turns, scope: scope)

        let selectedSha: String? = if case .commit(let sha) = scope { sha } else { nil }
        commits = input.commits.map { commit in
            CommitEntry(
                sha: commit.sha, shortSha: commit.shortSha, subject: commit.subject, author: commit.author, authorTime: commit.authorTime,
                isSelected: selectedSha.map { commit.sha.hasPrefix($0) || $0.hasPrefix(commit.sha) } ?? false)
        }
        commitsEnabled = fallback == nil && input.mergeBase != nil
        let head = set.flatMap { LeoScopeCardModel.headName($0.head) } ?? "HEAD"
        let count = input.commits.count
        commitsHeader = "\(head) \u{00B7} \(count) \(count == 1 ? "commit" : "commits") ahead of \(base ?? "the base")"

        let currentBranch: String? = if case .branch(let name)? = set?.head { name } else { nil }
        branches = input.branches.map { BranchEntry(name: $0, isCurrentBase: $0 == base, isEnabled: $0 != currentBranch) }
        compareEnabled = true
        hideWhitespace = input.hideWhitespace
        collapsesUnchanged = input.collapsesUnchanged
    }

    private static func turnEntries(_ list: LeoTurnList?, scope: LeoDiffScope) -> [TurnEntry] {
        guard let list, list.supported else { return [] }
        let shown: Int? = if case .turn(let range) = scope { range.seq } else { nil }
        return list.turns.prefix(maxTurns).map { turn in
            TurnEntry(
                range: turn.endCommit.map { LeoTurnRange(seq: turn.seq, baseline: turn.baselineCommit, end: $0) },
                title: turnTitle(turn), time: turn.endedAt ?? turn.startedAt,
                status: turn.isRunning ? "Running" : (turn.undone ? "Undone" : nil), isSelected: turn.seq == shown)
        }
    }

    static func turnTitle(_ turn: LeoTurnSnapshot) -> String {
        let line = turn.promptPreview.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        guard !line.isEmpty else { return "Turn \(turn.seq)" }
        guard line.count > maxTurnTitle else { return line }
        return String(line.prefix(maxTurnTitle)) + "\u{2026}"
    }
}
