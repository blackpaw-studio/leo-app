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

/// The Compare menu, as data: the two scopes, the branch's commits, Last turn (a later phase),
/// Compare with…, and the two toggles.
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
    }

    struct Entry: Equatable {
        var title: String
        var subtitle: String
        var isSelected = false
        var isEnabled = true
        var badge: String?
    }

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
    let lastTurn: Entry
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
        lastTurn = Entry(title: "Last turn", subtitle: "What the agent changed since your last message", isEnabled: false, badge: "LATER PHASE")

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
}
