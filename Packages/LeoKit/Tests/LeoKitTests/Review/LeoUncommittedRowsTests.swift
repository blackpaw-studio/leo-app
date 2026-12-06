import Foundation
import Testing

@testable import LeoKit

struct LeoUncommittedRowsTests {
    @Test func triStateFromHunkStates() {
        #expect(LeoFileStageState(hunks: [.staged, .staged]) == .staged)
        #expect(LeoFileStageState(hunks: [.unstaged, .unstaged]) == .unstaged)
        #expect(LeoFileStageState(hunks: [.staged, .unstaged]) == .partly)
        #expect(LeoFileStageState(hunks: [.unstaged, .partly]) == .partly)
        #expect(LeoFileStageState(hunks: [.partly]) == .partly)
        #expect(LeoFileStageState(hunks: []) == nil, "no hunks says nothing (binary, mode-only)")
    }

    struct StatusCase: CustomTestStringConvertible, Sendable {
        let index: Character
        let worktree: Character
        let expected: LeoFileStageState
        var testDescription: String { "\(index)\(worktree)" }
    }

    static let statusCases: [StatusCase] = [
        StatusCase(index: "M", worktree: ".", expected: .staged),
        StatusCase(index: "A", worktree: ".", expected: .staged),
        StatusCase(index: "D", worktree: ".", expected: .staged),
        StatusCase(index: "R", worktree: ".", expected: .staged),
        StatusCase(index: ".", worktree: "M", expected: .unstaged),
        StatusCase(index: ".", worktree: "D", expected: .unstaged),
        StatusCase(index: "?", worktree: "?", expected: .unstaged),
        StatusCase(index: "M", worktree: "M", expected: .partly),
        StatusCase(index: "A", worktree: "M", expected: .partly),
        StatusCase(index: "R", worktree: "M", expected: .partly),
    ]

    @Test(arguments: statusCases) func triStateFromStatusLetters(_ test: StatusCase) {
        #expect(LeoFileStageState(index: test.index, worktree: test.worktree) == test.expected)
    }

    @Test func partlyStagedSubtitle() {
        #expect(LeoFileStageState.partly.subtitle(stagedHunks: 2, of: 3) == "2 of 3 hunks staged")
        #expect(LeoFileStageState.partly.subtitle(stagedHunks: 1, of: 2) == "1 of 2 hunks staged")
        #expect(LeoFileStageState.partly.subtitle(stagedHunks: nil, of: nil) == "Partly staged", "counts not worked out yet")
        #expect(LeoFileStageState.partly.subtitle(stagedHunks: 0, of: 1) == "Partly staged", "one hunk, part of it staged")
        #expect(LeoFileStageState.staged.subtitle(stagedHunks: 3, of: 3) == nil)
        #expect(LeoFileStageState.unstaged.subtitle(stagedHunks: 0, of: 3) == nil)
    }

    @Test func checkboxTogglesTowardStagedUnlessFullyStaged() {
        #expect(LeoFileStageState.unstaged.toggleAction == .stage)
        #expect(LeoFileStageState.partly.toggleAction == .stage)
        #expect(LeoFileStageState.staged.toggleAction == .unstage)
    }
}

struct LeoCommitFormTests {
    @Test func summaryRequired() {
        #expect(LeoCommitForm.message(summary: "  ", description: "body") == nil)
        #expect(LeoCommitForm.message(summary: " Fix it ", description: "") == "Fix it")
        #expect(LeoCommitForm.message(summary: "Fix it", description: "\nWhy.\n") == "Fix it\n\nWhy.")
        #expect(
            LeoCommitForm.disabledReason(summary: " ", staged: .init(files: 1, hunks: 0), head: .branch("main"), offlineMachine: nil)
                == LeoCommitForm.summaryReason)
        #expect(LeoCommitForm.disabledReason(summary: "Fix", staged: .init(files: 1, hunks: 0), head: .branch("main"), offlineMachine: nil) == nil)
    }

    @Test func nothingStagedDisables() {
        #expect(
            LeoCommitForm.disabledReason(summary: "Fix", staged: .init(files: 0, hunks: 0), head: .branch("main"), offlineMachine: nil)
                == LeoCommitForm.nothingStagedReason)
    }

    @Test func detachedDisables() {
        let reason = LeoCommitForm.disabledReason(summary: "Fix", staged: .init(files: 2, hunks: 0), head: .detached("abc1234"), offlineMachine: nil)
        #expect(reason == "Detached HEAD: check out a branch to commit")
    }

    @Test func offlineBeatsEveryOtherReason() {
        let reason = LeoCommitForm.disabledReason(summary: "", staged: .init(files: 0, hunks: 0), head: .detached("a"), offlineMachine: "Dionysus")
        #expect(reason == "Dionysus is offline")
    }

    @Test func unbornCanMakeTheFirstCommit() {
        #expect(LeoCommitForm.disabledReason(summary: "Init", staged: .init(files: 1, hunks: 0), head: .unborn, offlineMachine: nil) == nil)
        #expect(LeoCommitForm.scopeLine(staged: .init(files: 1, hunks: 0), head: .unborn) == "Commits 1 file as the first commit")
    }

    @Test func countsFilesAndHunks() {
        let branch = LeoChangeHeadState.branch("feat/reopen-tab")
        #expect(LeoCommitForm.scopeLine(staged: .init(files: 2, hunks: 2), head: branch) == "Commits 2 files and 2 hunks to feat/reopen-tab")
        #expect(LeoCommitForm.scopeLine(staged: .init(files: 1, hunks: 1), head: branch) == "Commits 1 file and 1 hunk to feat/reopen-tab")
        #expect(LeoCommitForm.scopeLine(staged: .init(files: 3, hunks: 0), head: branch) == "Commits 3 files to feat/reopen-tab")
        #expect(LeoCommitForm.scopeLine(staged: .init(files: 0, hunks: 4), head: branch) == "Commits 4 hunks to feat/reopen-tab")
        #expect(
            LeoCommitForm.scopeLine(staged: .init(files: 1, hunks: 0, partlyUncounted: 1), head: branch)
                == "Commits 1 file and part of 1 file to feat/reopen-tab")
        #expect(LeoCommitForm.scopeLine(staged: .init(files: 0, hunks: 0), head: branch) == "Nothing staged")
    }

    @Test func stagedCountsFromRows() {
        let counts = LeoCommitForm.Staged(rows: [
            .init(state: .staged, stagedHunks: 3), .init(state: .partly, stagedHunks: 2), .init(state: .partly, stagedHunks: nil),
            .init(state: .unstaged, stagedHunks: 0),
        ])
        #expect(counts == .init(files: 1, hunks: 2, partlyUncounted: 1))
        #expect(counts.isEmpty == false)
    }
}

struct LeoHunkGuardTests {
    static func hunks(_ old: String, _ new: String) throws -> [LeoHunk] {
        guard case .hunks(let hunks) = try LeoHunkBuilder.hunks(old: old, new: new) else { return [] }
        return hunks
    }

    static let head = (1...12).map { "line \($0)\n" }.joined()

    @Test func newSideMatchesWhenTheWorktreeIsWhatWasShown() throws {
        let worktree = Self.head.replacingOccurrences(of: "line 6\n", with: "line 6 edited\n")
        let shown = try #require(try Self.hunks(Self.head, worktree).first)
        let fresh = try #require(try Self.hunks(Self.head, worktree).first)
        let diff = LeoFileDiff(
            path: "f", oldPath: nil, status: .modified, similarity: nil, oldMode: nil, newMode: nil, isBinary: false, isSubmodule: false,
            hunks: [fresh], isValidUTF8: true, oldBlob: nil, newBlob: nil)
        #expect(LeoHunkGuard.newSideMatches(shown, indexToWorktree: diff))
    }

    @Test func newSideRefusesAWorktreeThatMovedSinceItWasShown() throws {
        let shownWorktree = Self.head.replacingOccurrences(of: "line 6\n", with: "line 6 edited\n")
        let shown = try #require(try Self.hunks(Self.head, shownWorktree).first)
        // The agent edited the same spot again before the click.
        let nowWorktree = Self.head.replacingOccurrences(of: "line 6\n", with: "line 6 edited twice\n")
        let fresh = try Self.hunks(Self.head, nowWorktree)
        let diff = LeoFileDiff(
            path: "f", oldPath: nil, status: .modified, similarity: nil, oldMode: nil, newMode: nil, isBinary: false, isSubmodule: false,
            hunks: fresh, isValidUTF8: true, oldBlob: nil, newBlob: nil)
        #expect(!LeoHunkGuard.newSideMatches(shown, indexToWorktree: diff))
    }

    @Test func newSideRefusesLinesInsertedAboveSinceItWasShown() throws {
        let shownWorktree = Self.head.replacingOccurrences(of: "line 6\n", with: "line 6 edited\n")
        let shown = try #require(try Self.hunks(Self.head, shownWorktree).first)
        let nowWorktree = "new top\n" + shownWorktree
        let diff = LeoFileDiff(
            path: "f", oldPath: nil, status: .modified, similarity: nil, oldMode: nil, newMode: nil, isBinary: false, isSubmodule: false,
            hunks: try Self.hunks(Self.head, nowWorktree), isValidUTF8: true, oldBlob: nil, newBlob: nil)
        #expect(!LeoHunkGuard.newSideMatches(shown, indexToWorktree: diff))
    }

    @Test func oldSideMatchesTheTextItCameFrom() throws {
        let worktree = Self.head.replacingOccurrences(of: "line 6\n", with: "line 6 edited\n")
        let shown = try #require(try Self.hunks(Self.head, worktree).first)
        #expect(LeoHunkGuard.oldSideMatches(shown, text: Self.head))
        #expect(!LeoHunkGuard.oldSideMatches(shown, text: "x\n" + Self.head), "HEAD moved under the hunk")
        #expect(!LeoHunkGuard.oldSideMatches(shown, text: Self.head.replacingOccurrences(of: "line 6\n", with: "other\n")))
    }

    @Test func oldSideOfAnAddedFileMatchesAnEmptyText() throws {
        let shown = try #require(try Self.hunks("", "a\nb\n").first)
        #expect(LeoHunkGuard.oldSideMatches(shown, text: ""))
    }

    // MARK: Revert (a fresh index read)

    static let edited = head.replacingOccurrences(of: "line 6\n", with: "line 6 edited\n")

    @Test func revertIsAllowedWhenTheFreshIndexHasNothingOfTheHunk() throws {
        let shown = try #require(try Self.hunks(Self.head, Self.edited).first)
        #expect(LeoHunkGuard.revertRefusal(hunk: shown, head: Self.head, freshIndex: Self.head, worktree: Self.edited) == nil)
    }

    @Test func revertIsRefusedWhenTheFreshIndexAlreadyHasTheHunk() throws {
        let shown = try #require(try Self.hunks(Self.head, Self.edited).first)
        let refusal = LeoHunkGuard.revertRefusal(hunk: shown, head: Self.head, freshIndex: Self.edited, worktree: Self.edited)
        #expect(refusal == LeoHunkActions.unstageFirstReason)
    }

    @Test func revertIsRefusedWhenTheIndexCouldNotBeRead() throws {
        let shown = try #require(try Self.hunks(Self.head, Self.edited).first)
        let refusal = LeoHunkGuard.revertRefusal(hunk: shown, head: Self.head, freshIndex: nil, worktree: Self.edited)
        #expect(refusal == LeoHunkActions.stageUnknownReason)
    }
}
