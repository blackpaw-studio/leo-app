import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The hunk header's action slot: what each scope and stage state offers, why a disabled
/// action is disabled, and that pressing one reaches git with the hunk as shown.
@MainActor
@Suite(.serialized)
struct LeoDiffHunkActionsTests {
    static let head = LeoHunkStagingTests.head
    static let worktree = LeoHunkStagingTests.worktree

    /// `f.txt` in Uncommitted, HEAD → worktree, with the index at `index`.
    static func content(index: String?, scope: LeoDiffScope = .uncommitted) -> LeoDiffContent {
        let file = LeoChangedFile(diff: LeoGitFixtures.diff("f.txt", old: head, new: worktree), state: .loaded, additions: 3, deletions: 3)
        return LeoDiffContent(file: file, scope: scope, oldText: head, newSide: .text(worktree), indexText: index)
    }

    static func shown(_ content: LeoDiffContent, changes: LeoChangesRig? = nil) async -> LeoDiffViewRig {
        let rig = LeoDiffViewRig(size: NSSize(width: 1000, height: 900), texts: LeoFakeDiffTextSource(old: head, head: head), changes: changes)
        rig.controller.show(content)
        await rig.controller.settle()
        rig.layOut()
        return rig
    }

    @Test func anUnstagedHunkOffersStage() async throws {
        let rig = await Self.shown(Self.content(index: Self.head))
        defer { Task { await rig.close() } }

        #expect(rig.controller.hunkHeaderView(at: 1)?.originText == "Unstaged")
        let stage = try #require(rig.controller.hunkActionState(.stage, hunk: 1))
        #expect(stage.isEnabled)
        #expect(rig.controller.hunkActionState(.unstage, hunk: 1) == nil)
        let revert = try #require(rig.controller.hunkActionState(.revert, hunk: 1))
        #expect(!revert.isEnabled)
        #expect(revert.reason == LeoHunkActions.noWorkingFileReason, "a text side has no file to revert into")
    }

    @Test func aStagedHunkOffersUnstage() async throws {
        let rig = await Self.shown(Self.content(index: Self.worktree))
        defer { Task { await rig.close() } }

        #expect(rig.controller.hunkHeaderView(at: 1)?.originText == "Staged")
        #expect(try #require(rig.controller.hunkActionState(.unstage, hunk: 1)).isEnabled)
        #expect(rig.controller.hunkActionState(.stage, hunk: 1) == nil)
        #expect(rig.controller.hunkActionState(.revert, hunk: 1)?.isEnabled == false)
    }

    @Test func onTheWorkingFileRevertWaitsForItsStepAndUnsavedEditsBlockStaging() async throws {
        let directory = try LeoExecTestSupport.temporaryDirectory()
        defer { try? FileManager.default.removeItem(at: directory) }
        let path = directory.appendingPathComponent("f.txt")
        try Self.worktree.write(to: path, atomically: true, encoding: .utf8)
        let document = try await LeoEditorDocument.open(
            LeoEditorFileID(host: .local, path: path.path), access: LeoFileAccessor.local(), policy: .default)
        var content = Self.content(index: Self.head)
        content.newSide = .document(document)
        let rig = await Self.shown(content)
        defer { Task { await rig.close() } }

        let revert = rig.controller.hunkActionState(.revert, hunk: 1)
        // Revert is real now (no placeholder): an unstaged hunk of a working file is enabled.
        #expect(revert?.isEnabled == true)
        #expect(revert?.reason == nil)
        #expect(rig.controller.hunkActionState(.stage, hunk: 1)?.isEnabled == true)

        document.edit(Self.worktree + "unsaved\n", revision: document.contentRevision)
        let shown = try #require(rig.controller.content)
        let stage = rig.controller.actionItems(for: 1, content: shown).first { $0.action == .stage }
        #expect(stage?.disabledReason == LeoHunkActions.saveToStageReason)
    }

    @Test func aCommitsHunksOfferOnlyComment() async {
        let rig = await Self.shown(Self.content(index: nil, scope: .commit("abc1234")))
        defer { Task { await rig.close() } }

        for action in [LeoHunkAction.revert, .stage, .unstage] {
            #expect(rig.controller.hunkActionState(action, hunk: 0) == nil, "\(action)")
        }
    }

    @Test func hideWhitespaceMakesStageReadOnlyAndSaysSo() async {
        let changes = LeoChangesRig(LeoFakeChangesSource())
        await changes.model.setHideWhitespace(true)
        let rig = await Self.shown(Self.content(index: Self.head), changes: changes)
        defer { Task { await rig.close() } }

        let stage = rig.controller.hunkActionState(.stage, hunk: 1)
        #expect(stage?.isEnabled == false)
        #expect(stage?.reason == LeoHunkActions.hideWhitespaceReason)
    }

    @Test func pressingStageSendsTheShownHunkToGit() async {
        let (changes, git) = await LeoHunkStagingTests.rig()
        let rig = await Self.shown(Self.content(index: Self.head), changes: changes)
        defer { Task { await rig.close() } }

        rig.controller.perform(.stage, hunk: 1)
        await rig.controller.settle()

        guard case .stage(let patch)? = git.calls.first else {
            Issue.record("nothing staged: \(git.calls)")
            return
        }
        #expect(patch.contains("+edit B"))
        #expect(!patch.contains("edit A") && !patch.contains("edit C"))
    }
}
