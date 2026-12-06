import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The Uncommitted rows: tri-state checkboxes, "k of n hunks staged", Stage All and the file toggle.
@MainActor
struct LeoUncommittedRowsTests {
    static let head = LeoGitFixtures.lines(40)
    static let worktree = LeoGitFixtures.lines(40, edits: [2: "edit A", 20: "edit B", 38: "edit C"])

    static func source(_ stages: [String: LeoFileStageState], files: [(String, String, String)], untracked: Set<String> = []) -> LeoFakeGitSource {
        let inner = LeoFakeChangesSource {
            $0.probe = LeoGitFixtures.probe(stages, untracked: untracked)
            $0.lists[.uncommitted] = LeoGitFixtures.uncommitted(files)
            for file in LeoGitFixtures.uncommitted(files).files { $0.loaded[file.path] = file }
        }
        return LeoFakeGitSource(inner)
    }

    @Test func triStateFromHunkStates() async {
        let git = Self.source(["a.txt": .staged, "b.txt": .partly, "c.txt": .unstaged], files: [
            ("a.txt", Self.head, Self.worktree), ("b.txt", Self.head, Self.worktree), ("c.txt", Self.head, Self.worktree),
        ])
        let rig = await LeoChangesRig.uncommitted(git)
        let rows = LeoChangesRowModel.rows(for: rig.model)
        #expect(rows.map(\.stage) == [.staged, .partly, .unstaged])
        #expect(LeoChangesRowModel.rows(for: rig.model).allSatisfy { $0.stage != nil })
        await rig.model.setScope(.allChanges)
        #expect(LeoChangesRowModel.rows(for: rig.model).allSatisfy { $0.stage == nil }, "checkboxes only in Uncommitted")
    }

    @Test func partlyStagedSubtitle() async {
        // The middle edit is in the index; A and C aren't.
        let index = LeoGitFixtures.lines(40, edits: [20: "edit B"])
        let git = Self.source(["b.txt": .partly], files: [("b.txt", Self.head, Self.worktree)])
        git.update {
            $0.heads["b.txt"] = .text(Self.head)
            $0.indexes["b.txt"] = .text(index)
            $0.worktrees["b.txt"] = Self.worktree
        }
        let rig = await LeoChangesRig.uncommitted(git)
        await rig.model.git.settle()

        #expect(rig.model.git.hunkCounts["b.txt"] == .init(staged: 1, total: 3))
        #expect(LeoChangesRowModel.rows(for: rig.model).first?.stageSubtitle == "1 of 3 hunks staged")
    }

    @Test func stageAllStagesEveryFile() async {
        let git = Self.source(
            ["a.txt": .unstaged, "b.txt": .partly, "c.txt": .staged, "new.txt": .unstaged],
            files: [("a.txt", Self.head, Self.worktree), ("b.txt", Self.head, Self.worktree), ("c.txt", Self.head, Self.worktree), ("new.txt", "", "x\n")],
            untracked: ["new.txt"])
        let rig = await LeoChangesRig.uncommitted(git)
        rig.source.clearCalls()

        await rig.model.git.stageAll()

        #expect(git.calls == [.stageFiles(["a.txt", "b.txt", "new.txt"])], "one command; the staged file is left alone")
        #expect(rig.source.listCalls == 1, "the scope refreshes after")
    }

    @Test func stageAllSkipsAFileWithUnsavedEditsAndSaysSo() async {
        let git = Self.source(["a.txt": .unstaged, "b.txt": .unstaged], files: [("a.txt", Self.head, Self.worktree), ("b.txt", Self.head, Self.worktree)])
        let rig = await LeoChangesRig.uncommitted(git) { $0.isDirty = { $0.path.hasSuffix("/b.txt") } }

        await rig.model.git.stageAll()

        #expect(git.calls == [.stageFiles(["a.txt"])])
        #expect(rig.model.git.actionError == "b.txt has unsaved edits. Save to stage")
    }

    @Test func toggleStagesOrUnstagesTheWholeFile() async {
        let git = Self.source(["a.txt": .partly, "c.txt": .staged], files: [("a.txt", Self.head, Self.worktree), ("c.txt", Self.head, Self.worktree)])
        let rig = await LeoChangesRig.uncommitted(git)

        await rig.model.git.toggle("a.txt")
        await rig.model.git.toggle("c.txt")

        #expect(git.calls == [.stageFiles(["a.txt"]), .unstageFiles(["c.txt"])])
    }

    @Test func toggleRefusesADirtyBufferAndALossyName() async {
        let lossy = "bad\u{FFFD}.txt"
        let git = Self.source(["a.txt": .unstaged, lossy: .unstaged], files: [("a.txt", Self.head, Self.worktree), (lossy, Self.head, Self.worktree)])
        let rig = await LeoChangesRig.uncommitted(git) { $0.isDirty = { $0.path.hasSuffix("/a.txt") } }

        await rig.model.git.toggle("a.txt")
        #expect(rig.model.git.actionError == LeoHunkActions.saveToStageReason)
        await rig.model.git.toggle(lossy)
        #expect(rig.model.git.actionError == LeoHunkActions.lossyPathReason)
        #expect(git.calls.isEmpty)
    }
}

/// Stage and Unstage of one hunk: only that hunk's lines, and never a hunk the file moved out from.
@MainActor
struct LeoHunkStagingTests {
    static let head = LeoUncommittedRowsTests.head
    static let worktree = LeoUncommittedRowsTests.worktree

    static func rig(index: String = head, worktreeNow: String = worktree, stage: LeoFileStageState = .unstaged) async -> (LeoChangesRig, LeoFakeGitSource) {
        let git = LeoUncommittedRowsTests.source(["f.txt": stage], files: [("f.txt", head, worktree)])
        git.update {
            $0.indexDiffs["f.txt"] = LeoGitFixtures.diff("f.txt", old: index, new: worktreeNow)
            $0.heads["f.txt"] = .text(head)
            $0.indexes["f.txt"] = .text(index)
            $0.worktrees["f.txt"] = worktreeNow
        }
        return (await LeoChangesRig.uncommitted(git), git)
    }

    /// The hunk the diff view shows for the middle edit (HEAD → worktree).
    static var middle: LeoHunk { LeoGitFixtures.hunks(head, worktree)[1] }

    @Test func stageSendsOnlyTheShownHunksChanges() async throws {
        let (rig, git) = await Self.rig()

        await rig.model.git.stageHunk(Self.middle, path: "f.txt")

        guard case .stage(let patch)? = git.calls.first else {
            Issue.record("nothing staged: \(git.calls)")
            return
        }
        #expect(patch.contains("+edit B"))
        #expect(!patch.contains("edit A") && !patch.contains("edit C"))
        #expect(rig.model.git.actionError == nil)
    }

    @Test func stageRefusesAHunkTheFileMovedOutFrom() async {
        // The agent edited the middle line again after the diff was drawn.
        let (rig, git) = await Self.rig(worktreeNow: LeoGitFixtures.lines(40, edits: [2: "edit A", 20: "edit B again", 38: "edit C"]))

        await rig.model.git.stageHunk(Self.middle, path: "f.txt")

        #expect(git.calls.isEmpty)
        #expect(rig.model.git.actionError == LeoChangesGitController.changedSinceShownReason)
    }

    @Test func aHunkThatCantBeStagedAloneSaysSoAndStagesNothingElse() async {
        let (rig, git) = await Self.rig()
        git.update { $0.indexDiffs["f.txt"] = $0.indexDiffs["f.txt"].map(Self.notUTF8) }

        await rig.model.git.stageHunk(Self.middle, path: "f.txt")

        #expect(git.calls.isEmpty, "never the whole file instead")
        #expect(rig.model.git.actionError == "Can\u{2019}t stage this hunk on its own")
    }

    @Test func aHunkAlreadyInTheIndexSaysNothingIsLeft() async {
        let (rig, git) = await Self.rig(index: LeoGitFixtures.lines(40, edits: [20: "edit B"]))

        await rig.model.git.stageHunk(Self.middle, path: "f.txt")

        #expect(git.calls.isEmpty)
        #expect(rig.model.git.actionError == LeoChangesGitController.nothingToStageReason)
    }

    @Test func unstageTakesOnlyThatHunkOut() async {
        let (rig, git) = await Self.rig(index: LeoGitFixtures.lines(40, edits: [2: "edit A", 20: "edit B"]), stage: .partly)

        await rig.model.git.unstageHunk(Self.middle, path: "f.txt")

        guard case .unstage(let patch)? = git.calls.first else {
            Issue.record("nothing unstaged: \(git.calls)")
            return
        }
        #expect(patch.contains("+edit B"))
        #expect(!patch.contains("edit A"), "the other staged hunk stays staged")
    }

    @Test func unstageRefusesWhenHeadMovedUnderTheHunk() async {
        let (rig, git) = await Self.rig(index: LeoGitFixtures.lines(40, edits: [20: "edit B"]), stage: .staged)
        git.update { $0.heads["f.txt"] = .text("new first line\n" + Self.head) }

        await rig.model.git.unstageHunk(Self.middle, path: "f.txt")

        #expect(git.calls.isEmpty)
        #expect(rig.model.git.actionError == LeoChangesGitController.changedSinceShownReason)
    }

    @Test func aLockedIndexSaysGitIsBusy() async {
        let (rig, git) = await Self.rig()
        git.update { $0.nextFailure = LeoGitError.indexLocked }

        await rig.model.git.stageHunk(Self.middle, path: "f.txt")

        #expect(rig.model.git.actionError == "Git is busy (index.lock). Try again")
    }

    static func notUTF8(_ diff: LeoFileDiff) -> LeoFileDiff {
        LeoFileDiff(
            path: diff.path, oldPath: diff.oldPath, status: diff.status, similarity: nil, oldMode: diff.oldMode, newMode: diff.newMode,
            isBinary: false, isSubmodule: false, hunks: diff.hunks, isValidUTF8: false, oldBlob: nil, newBlob: nil)
    }
}

/// The commit form: summary required, the message sent, hook failures and a busy index.
@MainActor
struct LeoCommitFormTests {
    static func rig(head: LeoChangeHeadState = .branch("feat/reopen-tab"), stages: [String: LeoFileStageState] = ["a.txt": .staged]) async -> (LeoChangesRig, LeoFakeGitSource) {
        let files = stages.keys.sorted().map { ($0, LeoUncommittedRowsTests.head, LeoUncommittedRowsTests.worktree) }
        let inner = LeoFakeChangesSource {
            $0.probe = LeoGitFixtures.probe(stages)
            $0.lists[.uncommitted] = LeoGitFixtures.uncommitted(files, head: head)
            for file in LeoGitFixtures.uncommitted(files).files { $0.loaded[file.path] = file }
        }
        let git = LeoFakeGitSource(inner)
        return (await LeoChangesRig.uncommitted(git), git)
    }

    @Test func commitSendsTheMessageClearsTheFormAndRefreshes() async {
        let (rig, git) = await Self.rig()
        rig.source.clearCalls()
        rig.model.git.summary = "Skip missing files on reopen"
        rig.model.git.details = "Tabs whose file is gone are dropped."

        await rig.model.git.commit()

        #expect(git.calls == [.commit("Skip missing files on reopen\n\nTabs whose file is gone are dropped.")])
        #expect(rig.model.git.summary.isEmpty && rig.model.git.details.isEmpty)
        #expect(rig.source.listCalls == 1)
    }

    @Test func aSignatureThatCantBeReadSaysSoAndCommitsNothing() async {
        let (rig, git) = await Self.rig()
        git.update { $0.signatureFailure = LeoGitError.command(.timedOut) }
        await rig.model.refresh(.manual)
        rig.source.clearCalls()
        rig.model.git.summary = "Skip missing files"

        await rig.model.git.commit()

        #expect(git.calls.isEmpty)
        #expect(rig.model.git.actionError == LeoChangesGitController.cantCheckStagedReason)
    }

    @Test func summaryRequired() async {
        let (rig, git) = await Self.rig()
        rig.model.git.summary = "   "
        #expect(rig.model.git.commitDisabledReason == LeoCommitForm.summaryReason)
        await rig.model.git.commit()
        #expect(git.calls.isEmpty)
    }

    @Test func countsFilesAndHunks() async {
        let (rig, _) = await Self.rig(stages: ["a.txt": .staged, "b.txt": .staged, "c.txt": .unstaged])
        #expect(rig.model.git.commitScopeLine == "Commits 2 files to feat/reopen-tab")
    }

    @Test func detachedDisables() async {
        let (rig, git) = await Self.rig(head: .detached("abc1234"))
        rig.model.git.summary = "Fix"
        #expect(rig.model.git.commitDisabledReason == "Detached HEAD: check out a branch to commit")
        await rig.model.git.commit()
        #expect(git.calls.isEmpty)
    }

    @Test func workingAgentShowsNote() async {
        let (rig, _) = await Self.rig()
        #expect(rig.model.git.workingNote == nil)
        rig.working.send(true)
        #expect(rig.model.git.workingNote == "alfred is still working; its next edits won\u{2019}t be in this commit")
    }

    @Test func hookFailureShowsTailKeepsMessage() async {
        let (rig, git) = await Self.rig()
        rig.model.git.summary = "Fix"
        git.update { $0.nextFailure = LeoGitError.commitFailed(status: 1, output: "lint: trailing space\npre-commit hook failed") }

        await rig.model.git.commit()

        #expect(rig.model.git.commitFailure == "lint: trailing space\npre-commit hook failed")
        #expect(rig.model.git.summary == "Fix", "the message stays in the form")
        rig.model.git.dismissCommitFailure()
        #expect(rig.model.git.commitFailure == nil)
    }

    @Test func indexLockedShowsGitBusy() async {
        let (rig, git) = await Self.rig()
        rig.model.git.summary = "Fix"
        git.update { $0.nextFailure = LeoGitError.indexLocked }

        await rig.model.git.commit()

        #expect(rig.model.git.actionError == "Git is busy (index.lock). Try again")
        #expect(rig.model.git.summary == "Fix")
    }
}

/// Discard is the one file action with no Undo: it always asks first.
@MainActor
struct LeoDiscardTests {
    @Test func alwaysConfirmsFirst() async {
        let (rig, git) = await LeoCommitFormTests.rig(stages: ["Sources/a.txt": .unstaged])
        var prompts: [LeoChangesGitController.DiscardPrompt] = []

        await rig.model.git.discard("Sources/a.txt") { prompts.append($0); return false }
        #expect(prompts.count == 1)
        #expect(git.calls.isEmpty, "Cancel discards nothing")

        await rig.model.git.discard("Sources/a.txt") { prompts.append($0); return true }
        #expect(prompts.count == 2)
        #expect(git.calls == [.discard("Sources/a.txt", oldPath: nil)])
    }

    @Test func promptSaysWhatIsLostAndThatItCantBeUndone() async {
        let (rig, _) = await LeoCommitFormTests.rig(stages: ["Sources/a.txt": .unstaged])
        let prompt = rig.model.git.discardPrompt(for: "Sources/a.txt")
        #expect(prompt?.title == "Discard changes to a.txt?")
        #expect(
            prompt?.message
                == "This removes 1 added and 1 removed line from the working copy on This Mac, including alfred\u{2019}s edits since the last commit. You can\u{2019}t undo this.")
    }

    static func fingerprint(_ oid: String) -> LeoGitFingerprint {
        LeoGitFingerprint(worktree: ["Sources/a.txt": oid], index: ["Sources/a.txt": ["100644 \(oid) 0"]])
    }

    @Test func aFileThatChangesWhileTheSheetIsUpIsNotDiscarded() async {
        let (rig, git) = await LeoCommitFormTests.rig(stages: ["Sources/a.txt": .unstaged])
        git.update { $0.fingerprints["Sources/a.txt"] = Self.fingerprint("aaa1") }

        await rig.model.git.discard("Sources/a.txt") { _ in
            git.update { $0.fingerprints["Sources/a.txt"] = Self.fingerprint("bbb2") }  // the agent edits again
            return true
        }

        #expect(git.calls.isEmpty, "edits the sheet never counted are kept")
        #expect(rig.model.git.actionError == LeoChangesGitController.changedSinceShownReason)
    }

    @Test func theSheetCountsWhatIsThereWhenItAsks() async {
        let (rig, git) = await LeoCommitFormTests.rig(stages: ["Sources/a.txt": .unstaged])
        git.update { $0.previewCounts["Sources/a.txt"] = (additions: 7, deletions: 2) }  // more than the list last saw
        var prompts: [LeoChangesGitController.DiscardPrompt] = []

        await rig.model.git.discard("Sources/a.txt") { prompts.append($0); return false }

        #expect(prompts.first?.message.contains("This removes 7 added and 2 removed lines") == true)
    }

    @Test func aFileWithUnsavedEditsIsNotDiscardedUntilTheyAreSaved() async {
        let git = LeoUncommittedRowsTests.source(["Sources/a.txt": .unstaged], files: [("Sources/a.txt", LeoUncommittedRowsTests.head, LeoUncommittedRowsTests.worktree)])
        let rig = await LeoChangesRig.uncommitted(git) { $0.isDirty = { $0.path.hasSuffix("/Sources/a.txt") } }
        var asked = false

        await rig.model.git.discard("Sources/a.txt") { _ in asked = true; return true }

        #expect(!asked, "no question is asked about throwing away a buffer nobody saved")
        #expect(git.calls.isEmpty, "and no git command runs")
        #expect(rig.model.git.actionError == LeoHunkActions.saveOrUndoFirstReason)
        #expect(LeoHunkActions.saveOrUndoFirstReason == "Save or undo your edits first")
    }

    @Test func aLossyNameIsNeverDiscarded() async {
        let lossy = "bad\u{FFFD}.txt"
        let (rig, git) = await LeoCommitFormTests.rig(stages: [lossy: .unstaged])
        var asked = false
        await rig.model.git.discard(lossy) { _ in asked = true; return true }
        #expect(!asked && git.calls.isEmpty)
        #expect(rig.model.git.actionError == LeoHunkActions.lossyPathReason)
    }
}
