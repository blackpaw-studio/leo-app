import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Revert in Uncommitted reads the index again before it acts: a hunk staged
/// since the diff was worked out (an agent's `git add`, before the next
/// refresh) is refused with "Unstage first", and an index that can't be read
/// refuses too.
@MainActor
struct LeoHunkRevertStageGuardTests {
    @Test func hunkStagedSinceLoadIsRefused() async throws {
        let repo = try await LeoRevertRepo.make()
        defer { repo.cleanup() }
        let rig = await repo.show(scope: .uncommitted)
        defer { Task { await rig.close() } }
        await rig.controller.settle()
        try #require(rig.controller.hunks.count == 1, "line 30, against HEAD")
        try #require(rig.controller.revertAvailability(at: 0) == .enabled)

        try await repo.git(["add", "a.swift"])  // no refresh: the diff still has it unstaged
        await rig.controller.revertHunk(at: 0)
        #expect(try repo.read("a.swift") == LeoRevertRepo.worktree, "nothing reverted")
        #expect(rig.controller.revertNotice == .failed(LeoDiffEditRule.unstageFirstReason))
        await rig.controller.settle()
        #expect(rig.controller.revertAvailability(at: 0) == .disabled(LeoDiffEditRule.unstageFirstReason))
    }

    @Test func indexUnreadableAtRevertIsRefused() async throws {
        let fixture = try LeoDiffDocumentRig()
        defer { Task { await fixture.close() } }
        try await fixture.show(scope: .uncommitted)
        await fixture.controller.settle()
        try #require(fixture.controller.revertAvailability(at: 0) == .enabled)

        fixture.rig.texts.setIndex(nil)
        await fixture.controller.revertHunk(at: 0)
        #expect(fixture.disk == LeoDiffFixtures.new, "nothing reverted")
        #expect(fixture.controller.revertNotice == .failed(LeoDiffEditRule.stageUnknownReason))
    }
}
