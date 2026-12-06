import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Revert in a real repository: a branch with a committed edit (line 10) and
/// an uncommitted one (line 30), loaded through the row's real git source.
@MainActor
struct LeoHunkRevertIntegrationTests {
    @Test func revertCommittedHunkIntoCleanFile() async throws {
        let repo = try await LeoRevertRepo.make()
        defer { repo.cleanup() }
        let rig = await repo.show()
        defer { Task { await rig.close() } }
        try #require(rig.controller.hunks.count == 2, "the committed and the uncommitted edit")

        await rig.controller.settle()
        await rig.controller.revertHunk(at: try LeoRevertRepo.hunk(containingNewLine: 10, in: rig.controller))
        #expect(try repo.read("a.swift") == LeoRevertRepo.text([30: "let thirty = 30"]), "line 10 is main's again; line 30 untouched")
        #expect(rig.controller.revertNotice == .reverted)
        let mergeBase = try await repo.git(["merge-base", "HEAD", "main"]).trimmingCharacters(in: .whitespacesAndNewlines)
        let remaining = try await repo.git(["diff", "-U0", mergeBase, "--", "a.swift"])
        #expect(!remaining.contains("ten") && remaining.contains("+let thirty = 30"))
    }

    @Test func revertIntoDirtyBuffer() async throws {
        let repo = try await LeoRevertRepo.make()
        defer { repo.cleanup() }
        let rig = await repo.show()
        defer { Task { await rig.close() } }
        let new = try #require(rig.controller.newSide)
        let document = try #require(rig.controller.content?.document)
        new.typeAsOneEvent("// typed\n")
        try #require(document.isDirty)

        // The uncommitted hunk goes back to HEAD, in the buffer only (once its origin is known).
        await rig.controller.settle()
        await rig.controller.revertHunk(at: try LeoRevertRepo.hunk(containingNewLine: 30, in: rig.controller))
        #expect(document.buffer.text == "// typed\n" + LeoRevertRepo.text([10: "let ten = 10"]))
        #expect(try repo.read("a.swift") == LeoRevertRepo.worktree, "nothing saved")

        document.buffer.undoManager.undo()
        #expect(document.buffer.text == "// typed\n" + LeoRevertRepo.worktree)
    }
}
