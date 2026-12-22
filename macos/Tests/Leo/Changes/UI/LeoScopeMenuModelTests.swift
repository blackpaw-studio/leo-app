import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The scope card and the Compare menu's contents, as data.
struct LeoScopeMenuModelTests {
    private func commit(_ sha: String, _ subject: String, ageSeconds: TimeInterval) -> LeoGitCommit {
        LeoGitCommit(
            sha: sha + String(repeating: "0", count: 33), shortSha: sha, author: "leo-app",
            authorTime: Date(timeIntervalSince1970: 10_000 - ageSeconds), subject: subject)
    }

    private func input(
        scope: LeoDiffScope = .allChanges, set: LeoChangeSet? = LeoChangesFixtures.set([LeoChangesFixtures.listed("a.txt")]),
        commits: [LeoGitCommit] = [], branches: [String] = [], hideWhitespace: Bool = false, collapse: Bool = true,
        turns: LeoTurnList? = nil
    ) -> LeoScopeMenuModel.Input {
        LeoScopeMenuModel.Input(
            scope: scope, set: set, allChangesCount: 6, uncommittedCount: 3, commits: commits, branches: branches,
            hideWhitespace: hideWhitespace, collapsesUnchanged: collapse, mergeBase: set?.mergeBase, base: set?.base, turns: turns)
    }

    private func turns(_ turns: [LeoTurnSnapshot]) -> LeoScopeMenuModel.Input {
        input(turns: LeoTurnFixtures.list(turns))
    }

    @Test func turnsKeepTheListsOrderCappedAtTen() {
        let menu = LeoScopeMenuModel(turns((1...12).reversed().map { LeoTurnFixtures.turn($0, preview: "turn \($0)") }))

        #expect(menu.turns.map(\.title) == (3...12).reversed().map { "turn \($0)" })
        #expect(menu.turns.first?.range == LeoTurnFixtures.range(12))
    }

    @Test func theShownTurnIsTheOneMarked() {
        let menu = LeoScopeMenuModel(input(
            scope: .turn(LeoTurnFixtures.range(1)), turns: LeoTurnFixtures.list([LeoTurnFixtures.turn(2), LeoTurnFixtures.turn(1)])))

        #expect(menu.turns.map(\.isSelected) == [false, true])
        #expect(!menu.allChanges.isSelected && !menu.uncommitted.isSelected)
    }

    @Test func anUndoneTurnSaysSoAndARunningOneCantBeChosen() {
        let menu = LeoScopeMenuModel(turns([
            LeoTurnFixtures.turn(3, running: true), LeoTurnFixtures.turn(2, undone: true), LeoTurnFixtures.turn(1),
        ]))

        #expect(menu.turns.map(\.status) == ["Running", "Undone", nil])
        #expect(menu.turns.map(\.isEnabled) == [false, true, true])
    }

    @Test(arguments: [nil, LeoTurnList(supported: false, reason: "not_git"), LeoTurnList(supported: true)])
    func withNoTurnsToShowTheSectionIsHidden(list: LeoTurnList?) {
        #expect(LeoScopeMenuModel(input(turns: list)).turns.isEmpty)
    }

    @Test func aPromptIsShownOnOneLineAndCutShort() throws {
        let long = String(repeating: "word ", count: 40)
        let menu = LeoScopeMenuModel(turns([
            LeoTurnFixtures.turn(3, preview: "fix the\n\n  parser\ttoo"), LeoTurnFixtures.turn(2, preview: " \n "),
            LeoTurnFixtures.turn(1, preview: long),
        ]))

        try #require(menu.turns.count == 3)
        #expect(menu.turns[0].title == "fix the parser too")
        #expect(menu.turns[1].title == "Turn 2")
        #expect(menu.turns[2].title.hasSuffix("\u{2026}") && menu.turns[2].title.count <= LeoScopeMenuModel.maxTurnTitle + 1)
    }

    @Test func allChangesAndUncommittedCarryTheirCounts() {
        let menu = LeoScopeMenuModel(input())

        #expect(menu.allChanges.title == "All changes")
        #expect(menu.allChanges.subtitle == "Branch vs main, plus uncommitted \u{00B7} 6 files")
        #expect(menu.uncommitted.title == "Uncommitted")
        #expect(menu.uncommitted.subtitle == "Staged and unstaged \u{00B7} 3 files")
        #expect(menu.allChanges.isSelected && !menu.uncommitted.isSelected)
    }

    @Test func commitsNewestFirst() {
        // `commits(from:)` is newest first by branch order. A rebase keeps old author dates on newer
        // commits, so the author times here disagree with that order and must not re-sort it.
        let menu = LeoScopeMenuModel(input(commits: [
            commit("3f2a91c", "Newest", ageSeconds: 4_000), commit("9b1e044", "Second", ageSeconds: 100),
            commit("e5f1b38", "Oldest", ageSeconds: 2_400),
        ]))

        #expect(menu.commits.map(\.subject) == ["Newest", "Second", "Oldest"])
        #expect(menu.commits.first?.shortSha == "3f2a91c")
        #expect(menu.commitsEnabled)
    }

    @Test func theSelectedCommitIsMarked() {
        let menu = LeoScopeMenuModel(input(
            scope: .commit("3f2a91c" + String(repeating: "0", count: 33)),
            commits: [commit("3f2a91c", "A", ageSeconds: 1), commit("9b1e044", "B", ageSeconds: 2)]))

        #expect(menu.commits.map(\.isSelected) == [true, false])
    }

    @Test func commitSubmenuHeaderCountsCommitsAheadOfTheBase() {
        let menu = LeoScopeMenuModel(input(commits: [commit("a", "A", ageSeconds: 1), commit("b", "B", ageSeconds: 2)]))

        #expect(menu.commitsHeader == "feat \u{00B7} 2 commits ahead of main")
    }

    @Test func compareWithListsLocalBranches() {
        let menu = LeoScopeMenuModel(input(branches: ["develop", "main", "feat"]))

        #expect(menu.branches.map(\.name) == ["develop", "main", "feat"])
        // The base in use is the one marked; the branch HEAD is on can't be its own base.
        #expect(menu.branches.map(\.isCurrentBase) == [false, true, false])
        #expect(menu.branches.map(\.isEnabled) == [true, true, false])
        #expect(menu.compareEnabled)
    }

    @Test func noMergeBaseOffersCompareWithAndDisablesCommit() {
        let set = LeoChangesFixtures.set([LeoChangesFixtures.listed("a.txt")], scope: .allChanges, base: "main", fallback: .noCommonAncestor(base: "main"))
        let menu = LeoScopeMenuModel(input(set: set, branches: ["main", "other"]))

        #expect(menu.commitsEnabled == false)
        #expect(menu.compareEnabled)
        #expect(menu.allChanges.subtitle == "No common ancestor with main, showing uncommitted changes")
    }

    @Test func noBaseBranchSaysSoAndStillOffersCompareWith() {
        let set = LeoChangesFixtures.set([], scope: .allChanges, base: nil, fallback: .noBaseBranch)
        let menu = LeoScopeMenuModel(input(set: set, branches: ["trunk"]))

        #expect(menu.allChanges.subtitle == "No base branch found, showing uncommitted changes")
        #expect(menu.compareEnabled)
    }

    @Test func togglesReflectTheModel() {
        let menu = LeoScopeMenuModel(input(hideWhitespace: true, collapse: false))

        #expect(menu.hideWhitespace)
        #expect(menu.collapsesUnchanged == false)
    }

    // MARK: Card

    @Test func cardNamesTheBaseAndBranch() {
        let card = LeoScopeCardModel(scope: .allChanges, set: LeoChangesFixtures.set([]))

        #expect(card.title == "All changes")
        #expect(card.subtitle == "main\u{2026}feat + uncommitted")
    }

    @Test func detachedShowsShortSha() {
        // A full object id, as a source that didn't shorten it would hand over.
        let set = LeoChangeSet(
            scope: .allChanges, base: "main", mergeBase: "mb", head: .detached("a1b2c3d4e5f60718293a4b5c6d7e8f9012345678"), files: [],
            capturedAt: .distantPast)
        let card = LeoScopeCardModel(scope: .allChanges, set: set)

        #expect(card.subtitle == "main\u{2026}a1b2c3d + uncommitted")
    }

    @Test func fallbackLabelNeverShowsAnEmptyBase() {
        for fallback in [LeoChangeFallback.noCommonAncestor(base: "main"), .noBaseBranch] {
            let set = LeoChangesFixtures.set([], scope: .allChanges, base: nil, fallback: fallback)
            let card = LeoScopeCardModel(scope: .allChanges, set: set)

            #expect(card.title == "Uncommitted")
            #expect(card.subtitle.hasPrefix("No "))
            #expect(!card.subtitle.contains("vs \u{2026}") && !card.subtitle.hasSuffix("vs "))
        }
    }

    @Test func cardForACommitShowsItsShortSha() {
        let card = LeoScopeCardModel(scope: .commit("3f2a91c0000"), set: LeoChangesFixtures.set([], scope: .commit("3f2a91c0000")))

        #expect(card.title == "Commit 3f2a91c")
    }

    @Test func cardBeforeAnythingLoadedHasNoSubtitle() {
        #expect(LeoScopeCardModel(scope: .uncommitted, set: nil).subtitle == "Staged and unstaged")
    }
}
