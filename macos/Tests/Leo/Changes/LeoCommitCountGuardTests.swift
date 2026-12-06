import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A hunk count from an older index never reaches the commit line or the commit guard: the agent can
/// `git add -p` between the poll and the press, and Commit must not record more than the line said.
@MainActor
struct LeoCommitCountGuardTests {
    private typealias Rows = LeoUncommittedRowsTests

    private func partlyStagedRig() async -> (LeoChangesRig, LeoFakeGitSource) {
        let git = Rows.source(["b.txt": .partly], files: [("b.txt", Rows.head, Rows.worktree)])
        git.update {
            $0.heads["b.txt"] = .text(Rows.head)
            $0.indexes["b.txt"] = .text(LeoGitFixtures.lines(40, edits: [20: "edit B"]))
            $0.worktrees["b.txt"] = Rows.worktree
        }
        let rig = await LeoChangesRig.uncommitted(git)
        await rig.model.git.settle()
        rig.model.git.summary = "Fix"
        return (rig, git)
    }

    @Test func aCountFromAnOlderIndexDisablesCommitAndIsNotOnTheLine() async {
        let (rig, git) = await partlyStagedRig()
        let controller = rig.model.git
        #expect(controller.hunkCounts["b.txt"] == .init(staged: 1, total: 3))
        #expect(controller.commitDisabledReason == nil)
        #expect(controller.commitScopeLine == "Commits 1 hunk to feat/reopen-tab")

        // The agent runs `git add -p`: the index moves, and the recount has not landed.
        controller.receive(LeoGitFixtures.probe(["b.txt": .partly], head: "h2"))

        #expect(controller.commitDisabledReason == LeoChangesGitController.countingReason)
        #expect(!controller.commitScopeLine.contains("1 hunk"), "the old count is not shown: \(controller.commitScopeLine)")
        #expect(LeoChangesRowModel.rows(for: rig.model).first?.stageSubtitle == "1 of 3 hunks staged", "the row keeps the old count meanwhile")
        await controller.commit()
        #expect(git.calls.isEmpty, "nothing is committed while the count is old")
    }

    @Test func afterTheRecountCommitIsEnabledWithTheRightNumber() async {
        let (rig, git) = await partlyStagedRig()
        let controller = rig.model.git
        controller.receive(LeoGitFixtures.probe(["b.txt": .partly], head: "h2"))
        git.update { $0.indexes["b.txt"] = .text(LeoGitFixtures.lines(40, edits: [2: "edit A", 20: "edit B"])) }

        controller.diffsLoaded([])
        await controller.settle()

        #expect(controller.commitDisabledReason == nil)
        #expect(controller.commitScopeLine == "Commits 2 hunks to feat/reopen-tab")
    }

    @Test func aPartlyStagedFileThatCannotBeCountedDoesNotHoldCommitForever() async {
        let git = Rows.source(["b.txt": .partly], files: [("b.txt", Rows.head, Rows.worktree)])
        let rig = await LeoChangesRig.uncommitted(git) { _ = $0 }
        await rig.model.git.settle()
        rig.model.git.summary = "Fix"
        // Whitespace hidden: the hunks the diff shows are not git's, so none can be counted.
        await rig.model.setHideWhitespace(true)
        await rig.model.settle()

        #expect(rig.model.git.commitDisabledReason == nil)
        #expect(rig.model.git.commitScopeLine == "Commits part of 1 file to feat/reopen-tab")
    }
}
