import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// LeoKit gives the Uncommitted and Commit scopes no base and no merge-base. The Compare menu keeps
/// what the last All changes load found, so Commit ▸ stays usable and its header still names the base.
@MainActor
struct LeoScopeMenuKnownBaseTests {
    private static let separator = "\u{00B7}"

    private func commit(_ sha: String) -> LeoGitCommit {
        LeoGitCommit(sha: sha, shortSha: String(sha.prefix(7)), author: "Evan", authorTime: Date(timeIntervalSince1970: 0), subject: "s")
    }

    /// The set LeoKit returns outside All changes: no base, no merge-base.
    private func bareSet(_ scope: LeoDiffScope) -> LeoChangeSet {
        LeoChangeSet(
            scope: scope, base: nil, mergeBase: nil, head: .branch("feat/x"), fallback: nil, files: [LeoChangesFixtures.listed("a.txt")],
            capturedAt: .distantPast)
    }

    private func input(_ scope: LeoDiffScope) -> LeoScopeMenuModel.Input {
        LeoScopeMenuModel.Input(
            scope: scope, set: bareSet(scope), allChangesCount: 6, uncommittedCount: 3, commits: [commit("aaaaaaa1"), commit("bbbbbbb2")],
            branches: ["main"], hideWhitespace: false, collapsesUnchanged: true, mergeBase: "mb", base: "main")
    }

    @Test func commitIsEnabledInTheUncommittedScope() {
        let menu = LeoScopeMenuModel(input(.uncommitted))

        #expect(menu.commitsEnabled)
        #expect(menu.commitsHeader == "feat/x \(Self.separator) 2 commits ahead of main")
    }

    @Test func commitIsEnabledInTheCommitScope() {
        let menu = LeoScopeMenuModel(input(.commit("aaaaaaa1")))

        #expect(menu.commitsEnabled)
        #expect(menu.commitsHeader == "feat/x \(Self.separator) 2 commits ahead of main")
    }

    @Test func noKnownMergeBaseStillDisablesCommit() {
        var bare = input(.uncommitted)
        bare.mergeBase = nil

        #expect(!LeoScopeMenuModel(bare).commitsEnabled)
    }

    @Test func theBranchThatIsTheBaseIsMarkedInEveryScope() {
        let menu = LeoScopeMenuModel(input(.uncommitted))

        #expect(menu.branches.map(\.isCurrentBase) == [true])
    }

    @Test func theModelKeepsTheBaseAndMergeBaseAcrossScopes() async {
        let source = LeoFakeChangesSource {
            $0.lists[.allChanges] = LeoChangesFixtures.set([LeoChangesFixtures.listed("a.txt")])
            $0.lists[.uncommitted] = LeoChangeSet.bare(.uncommitted)
        }
        let rig = LeoChangesRig(source)
        await rig.model.open()

        await rig.model.setScope(.uncommitted)

        #expect(rig.model.knownMergeBase == "mb")
        #expect(rig.model.knownBase == "main")
    }

    @Test func theNavigatorsMenuOffersCommitsInTheUncommittedScope() async throws {
        let source = LeoFakeChangesSource {
            $0.lists[.allChanges] = LeoChangesFixtures.set([LeoChangesFixtures.listed("a.txt")])
            $0.lists[.uncommitted] = LeoChangeSet.bare(.uncommitted)
        }
        let rig = LeoChangesRig(source)
        await rig.model.open()
        await rig.model.setScope(.uncommitted)
        let navigator = LeoChangesNavigatorViewController(model: rig.model)

        let menu = navigator.makeScopeMenu(commits: [commit("aaaaaaa1")], branches: ["main"])

        let item = try #require(menu.items.first { $0.title == "Commit" })
        #expect(item.isEnabled)
        #expect(item.submenu?.items.first?.title.contains("ahead of main") == true)
    }
}

extension LeoChangeSet {
    /// The set LeoKit returns outside All changes: no base, no merge-base.
    fileprivate static func bare(_ scope: LeoDiffScope) -> LeoChangeSet {
        LeoChangeSet(
            scope: scope, base: nil, mergeBase: nil, head: .branch("feat"), fallback: nil, files: [LeoChangesFixtures.listed("a.txt")],
            capturedAt: .distantPast)
    }
}
