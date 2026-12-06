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
        #expect(rig.controller.revertAvailability(at: 0) == .disabled(LeoDiffEditRule.unstageFirstReason))
        #expect(rig.controller.hunkHeaderView(at: 0)?.revertButton.isEnabled == false)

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
}
