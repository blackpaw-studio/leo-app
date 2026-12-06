import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A file whose name git can't be told about from Leo (a lossy decode) stays out of the Changes
/// header's checkbox, which would otherwise never reach "all staged"; the header says how many.
@MainActor
struct LeoChangesLossyHeaderTests {
    static let head = LeoUncommittedRowsTests.head
    static let worktree = LeoUncommittedRowsTests.worktree
    static let lossy = "bad\u{FFFD}.txt"

    static func rig(_ normal: LeoFileStageState) async -> (LeoChangesRig, LeoFakeGitSource) {
        let git = LeoUncommittedRowsTests.source(
            [lossy: .unstaged, "a.txt": normal], files: [(lossy, head, worktree), ("a.txt", head, worktree)])
        return (await LeoChangesRig.uncommitted(git), git)
    }

    @Test func theHeaderStagesTheFilesItCanAndSaysHowManyItCant() async {
        let (rig, git) = await Self.rig(.unstaged)
        #expect(rig.model.git.overallStage == .unstaged)
        #expect(rig.model.git.unstageableNote == "1 file can\u{2019}t be staged from Leo")

        await rig.model.git.toggleAll()

        #expect(git.calls == [.stageFiles(["a.txt"])])
    }

    @Test func onceTheRestIsStagedTheHeaderUnstagesIt() async {
        let (rig, git) = await Self.rig(.staged)
        #expect(rig.model.git.overallStage == .staged, "the lossy file doesn't hold it at partly")

        await rig.model.git.toggleAll()

        #expect(git.calls == [.unstageFiles(["a.txt"])])
    }
}
