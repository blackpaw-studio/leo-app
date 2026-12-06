import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Each refresh of the review reads the shown file's HEAD and index again, so
/// Revert's state and All changes' origins follow a stage, an unstage or a
/// commit made since the diff was loaded.
@MainActor
struct LeoDiffGitTextsRefreshTests {
    @Test func stagingDisablesRevertOnTheNextRefresh() async throws {
        let repo = try await LeoRevertRepo.make()
        defer { repo.cleanup() }
        let rig = await repo.show(scope: .uncommitted)
        defer { Task { await rig.close() } }
        await rig.controller.settle()
        try #require(rig.controller.revertAvailability(at: 0) == .enabled)

        try await repo.git(["add", "a.swift"])
        await rig.changes.model.refresh()
        await rig.controller.settle()
        #expect(rig.controller.revertAvailability(at: 0) == .disabled(LeoHunkActions.unstageFirstReason))
        #expect(rig.controller.hunkActionState(.revert, hunk: 0)?.isEnabled == false)

        try await repo.git(["reset", "-q", "--", "a.swift"])
        await rig.changes.model.refresh()
        await rig.controller.settle()
        #expect(rig.controller.revertAvailability(at: 0) == .enabled, "unstaged again")
    }

    @Test func commitRefreshesHeadForOrigins() async throws {
        let repo = try await LeoRevertRepo.make()
        defer { repo.cleanup() }
        let rig = await repo.show()
        defer { Task { await rig.close() } }
        await rig.controller.settle()
        try #require(rig.controller.content?.headText == LeoRevertRepo.text([10: "let ten = 10"]))

        try await repo.git(["commit", "-q", "-am", "thirty"])
        await rig.changes.model.refresh()
        await rig.controller.settle()
        #expect(rig.controller.content?.headText == LeoRevertRepo.worktree, "HEAD has line 30 now")
    }

    /// A new index changes stage chips, not hunks: the diff isn't worked out again, and an edit's
    /// pending recompute (a Revert may be waiting on it) survives.
    @Test func anIndexChangeKeepsTheDiffAndAPendingRecompute() async throws {
        let sleeper = LeoDebounceSleeper()
        let rig = LeoDiffViewRig { $0.sleep = sleeper.sleep }
        defer { Task { await rig.close() } }
        rig.controller.show(LeoDiffFixtures.content())
        rig.layOut()
        let new = try #require(rig.controller.newSide)
        let head = rig.controller.content?.headText

        let relayouts = rig.controller.relayoutCount
        rig.controller.setGitTexts(head: head, index: "an index text")
        #expect(rig.controller.relayoutCount == relayouts, "same hunks: no re-diff on the main actor")

        new.buffer.setText("let typed = 1\n" + new.buffer.text)
        await leoWaitUntil { sleeper.pending == 1 }
        rig.controller.setGitTexts(head: head, index: "another index text")
        #expect(sleeper.pending == 1, "the edit's recompute is still waiting")
        #expect(rig.controller.relayoutCount == relayouts)

        sleeper.fire()
        await rig.controller.settle()
        #expect(rig.controller.recomputeCount == 1)
        #expect(rig.controller.layout?.newStyles.style(ofLine: 0) == .added, "the typed line is in the diff")
    }

    /// The inline view only shows origin chips: a new HEAD or index works those out again, with no layout.
    @Test func anIndexChangeInInlineModeDoesNoLayoutWork() async throws {
        let rig = LeoDiffViewRig()
        defer { Task { await rig.close() } }
        rig.controller.show(LeoDiffFixtures.content())
        rig.controller.setViewMode(.inline)
        rig.layOut()
        let head = rig.controller.content?.headText

        let relayouts = rig.controller.relayoutCount
        rig.controller.setGitTexts(head: head, index: "an index text")
        rig.controller.setGitTexts(head: "a new HEAD", index: "an index text")
        #expect(rig.controller.relayoutCount == relayouts, "no re-diff while inline")
        #expect(rig.controller.content?.indexText == "an index text", "the texts are kept")

        rig.controller.setViewMode(.sideBySide)
        #expect(rig.controller.content?.headText == "a new HEAD", "side by side builds its headers from them")
    }
}
