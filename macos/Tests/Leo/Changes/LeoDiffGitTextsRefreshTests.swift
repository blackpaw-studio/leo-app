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

    /// The reread after a stage can fail: what was known then must not stand in for what is true now.
    @Test func anIndexRereadThatFailsLeavesStageAndRevertDisabledNotTheOldState() async throws {
        let repo = try await LeoRevertRepo.make()
        defer { repo.cleanup() }
        let gate = LeoIndexReadGate()
        let rig = await repo.show(scope: .uncommitted) { LeoGatedIndexTexts(base: $0, gate: gate) }
        defer { Task { await rig.close() } }
        await rig.controller.settle()
        try #require(rig.controller.revertAvailability(at: 0) == .enabled)
        try #require(rig.controller.hunkActionState(.stage, hunk: 0)?.isEnabled == true)

        try await repo.git(["add", "a.swift"])
        gate.failsReads = true
        await rig.changes.model.refresh()
        await rig.controller.settle()

        #expect(rig.controller.revertAvailability(at: 0) == .disabled(LeoHunkActions.stageUnknownReason))
        #expect(rig.controller.hunkActionState(.stage, hunk: 0)?.isEnabled == false, "Stage waits until the index is known")
        #expect(rig.controller.hunkActionState(.revert, hunk: 0)?.isEnabled == false)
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

/// Flips whether the index can be read.
final class LeoIndexReadGate: @unchecked Sendable {
    private let lock = NSLock()
    private var failing = false
    var failsReads: Bool {
        get { lock.withLock { failing } }
        set { lock.withLock { failing = newValue } }
    }
}

/// The row's real git, except that the index can't be read once the gate says so.
struct LeoGatedIndexTexts: LeoDiffTextSource {
    struct Unreadable: Error {}
    let base: LeoGitChangesSource
    let gate: LeoIndexReadGate

    private static func data(_ blob: LeoFileBlob) throws -> Data? {
        switch blob {
        case .absent: nil
        case .text(let text): Data(text.utf8)
        case .undecodable: throw Unreadable()
        }
    }

    func versions(of file: LeoFileDiff, in set: LeoChangeSet) async -> LeoFileVersions {
        let real = await base.versions(of: file, in: set)
        let gate = gate
        return LeoFileVersions(
            mergeBase: { try Self.data(await real.mergeBase()) }, head: { try Self.data(await real.head()) },
            index: {
                if gate.failsReads { throw Unreadable() }
                return try Self.data(await real.index())
            })
    }

    func index(of file: LeoFileDiff) async throws -> LeoFileBlob { try await base.index(of: file) }

    func newestCommit(path: String, lines: ClosedRange<Int>) async throws -> String? {
        try await base.newestCommit(path: path, lines: lines)
    }
}
