import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// What the Compare menu lists (the branch's commits, the local branches) and "Compare with…".
@MainActor
struct LeoChangesModelScopeChoicesTests {
    private static func commit(_ sha: String) -> LeoGitCommit {
        LeoGitCommit(sha: sha, shortSha: String(sha.prefix(7)), author: "Evan", authorTime: Date(timeIntervalSince1970: 0), subject: "s")
    }

    private func openedRig(_ configure: @escaping (inout LeoFakeChangesSource.State) -> Void = { _ in }) async -> (LeoChangesRig, LeoFakeChangesSource) {
        let source = LeoFakeChangesSource {
            $0.lists[.allChanges] = LeoChangesFixtures.set([LeoChangesFixtures.listed("a.txt")])
            configure(&$0)
        }
        let rig = LeoChangesRig(source)
        await rig.model.open()
        return (rig, source)
    }

    @Test func choicesListTheCommitsAndBranchesTheSourceHas() async {
        let (rig, _) = await openedRig {
            $0.commits = [Self.commit("aaaaaaa1"), Self.commit("bbbbbbb2")]
            $0.branches = ["main", "release"]
        }

        let choices = await rig.model.scopeChoices()

        #expect(choices.commits.map(\.sha) == ["aaaaaaa1", "bbbbbbb2"])
        #expect(choices.branches == ["main", "release"])
    }

    @Test func noMergeBaseMeansNoCommitsToPickFrom() async {
        let (rig, _) = await openedRig {
            $0.lists[.allChanges] = LeoChangesFixtures.set([LeoChangesFixtures.listed("a.txt")], fallback: .noBaseBranch)
            $0.commits = [Self.commit("aaaaaaa1")]
            $0.branches = ["main"]
        }

        let choices = await rig.model.scopeChoices()

        #expect(choices.commits.isEmpty)
        #expect(choices.branches == ["main"])
    }

    @Test func choicesAreEmptyNotAnErrorWhenTheMachineCantBeAsked() async {
        let (rig, source) = await openedRig { $0.branches = ["main"] }
        source.update { $0.failure = LeoGitError.unaddressablePath("x") }

        let choices = await rig.model.scopeChoices()

        #expect(choices.commits.isEmpty && choices.branches.isEmpty)
    }

    @Test func comparingWithABranchSetsTheBaseAndShowsAllChanges() async {
        let (rig, source) = await openedRig()
        await rig.model.setScope(.uncommitted)

        await rig.model.setBase("release")

        #expect(source.bases == ["release"])
        #expect(rig.model.scope == .allChanges)
    }
}
