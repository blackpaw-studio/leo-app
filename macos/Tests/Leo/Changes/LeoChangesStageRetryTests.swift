import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Whole-file stage and unstage when a listed file has gone since the list was read: git refuses
/// the whole command over the one path, so the paths are probed again and tried once more without
/// it; git's own words never reach the user.
@MainActor
struct LeoChangesStageRetryTests {
    static let head = LeoUncommittedRowsTests.head
    static let worktree = LeoUncommittedRowsTests.worktree
    static let pathspec = LeoGitError.failed(status: 128, stderr: "fatal: pathspec 'new.txt' did not match any files")

    /// a.txt edited and new.txt untracked, as the list last saw them.
    static func rig() async -> (LeoChangesRig, LeoFakeGitSource) {
        let git = LeoUncommittedRowsTests.source(
            ["a.txt": .unstaged, "new.txt": .unstaged], files: [("a.txt", head, worktree), ("new.txt", "", "x\n")], untracked: ["new.txt"])
        let rig = await LeoChangesRig.uncommitted(git)
        // new.txt is deleted before the click: status no longer lists it.
        git.inner.update { $0.probe = LeoGitFixtures.probe(["a.txt": .unstaged]) }
        return (rig, git)
    }

    @Test func stageAllTriesAgainWithoutAFileThatIsGone() async {
        let (rig, git) = await Self.rig()
        git.update { $0.nextFailure = Self.pathspec }

        await rig.model.git.stageAll()

        #expect(git.calls == [.stageFiles(["a.txt", "new.txt"]), .stageFiles(["a.txt"])])
        #expect(rig.model.git.actionError == nil)
    }

    @Test func aSecondRefusalSaysSomeFilesChangedNeverGitsWords() async {
        let (rig, git) = await Self.rig()
        git.update { $0.failures = [Self.pathspec, LeoGitError.failed(status: 128, stderr: "fatal: pathspec 'a.txt' did not match any files")] }

        await rig.model.git.stageAll()

        #expect(git.calls.count == 2, "one retry, no more")
        #expect(rig.model.git.actionError == LeoChangesGitController.someFilesChangedReason)
    }

    @Test func aFileToggleTriesAgainToo() async {
        let (rig, git) = await Self.rig()
        git.inner.update { $0.probe = LeoGitFixtures.probe(["a.txt": .unstaged, "new.txt": .unstaged], untracked: ["new.txt"]) }
        git.update { $0.nextFailure = LeoGitError.failed(status: 128, stderr: "fatal: unable to index file 'a.txt'") }

        await rig.model.git.toggle("a.txt")

        #expect(git.calls == [.stageFiles(["a.txt"]), .stageFiles(["a.txt"])])
        #expect(rig.model.git.actionError == nil)
    }
}
