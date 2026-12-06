import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Typing re-diffs the file and rebuilds its hunk headers; blame answers
/// outlive the rebuild (keyed by HEAD and the hunk's HEAD lines), so git is
/// asked again only for lines it hasn't blamed.
@MainActor
struct LeoDiffViewBlameCacheTests {
    /// Edits the new side and waits for the re-diff and its origins.
    private func edit(_ rig: LeoDiffViewRig, _ sleeper: LeoDebounceSleeper, _ change: (String) -> String) async throws {
        let new = try #require(rig.controller.newSide)
        new.buffer.setText(change(new.buffer.text))
        await leoWaitUntil { sleeper.pending == 1 }
        sleeper.fire()
        await rig.controller.settle()
        rig.layOut()
        await rig.controller.settle()
    }

    @Test func editsInsideAndAboveACommittedHunkAskNoNewBlame() async throws {
        let sleeper = LeoDebounceSleeper()
        let rig = LeoDiffViewRig(size: NSSize(width: 1000, height: 1400)) { $0.sleep = sleeper.sleep }
        defer { Task { await rig.close() } }
        // HEAD has every edit: each hunk is committed.
        rig.controller.show(LeoDiffFixtures.content(headText: LeoDiffFixtures.new))
        rig.layOut()
        await rig.controller.settle()
        let asked = rig.texts.blameCalls.count
        try #require(asked >= 2, "the committed headers on screen were blamed")

        // Inside the first hunk (which then shows as uncommitted), then above it.
        try await edit(rig, sleeper) { $0.replacingOccurrences(of: "let tenB = 10\n", with: "let tenB = 11\n") }
        try await edit(rig, sleeper) { "let typed = 0\n" + $0 }
        #expect(rig.controller.recomputeCount == 2)

        #expect(rig.texts.blameCalls.count == asked, "nothing blamed again")
        let committed = (0..<rig.controller.hunks.count).compactMap { rig.controller.hunkHeaderView(at: $0)?.originText }
            .filter { $0 == "Committed · abc1234" }
        #expect(committed.count == asked - 1, "the other committed hunks keep their commit")
    }
}
