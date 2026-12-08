import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Integration-review fixes for the agent-edit merge: ⌘S during a merge
/// flashes the merge header, Compare… is only for an agent's row, and a
/// reload notice goes when the file is deleted.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LeoMergeGateFixesTests {
    private typealias Fixtures = LeoMergeFixtures

    private func conflictedPane(
        access: any LeoFileAccess, sandbox: LeoFileSandbox, agent: String?
    ) async throws -> (LeoEditorPaneViewController, LeoEditorDocument) {
        let model = LeoEditorPaneModel(makeAccess: { _ in access })
        let pane = LeoEditorPaneViewController(model: model)
        pane.agentName = { agent }
        pane.onCompare = { [weak pane] in pane?.showMerge(dependencies: .inline) }
        pane.loadViewIfNeeded()
        try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", Fixtures.base)))
        let document = try #require(model.document)
        document.buffer.replaceUndoably(with: Fixtures.mine, actionName: "Typing", isOwnGroup: true)
        try sandbox.file("a.txt", Fixtures.theirs)
        try #require(await document.checkDisk() == .conflict)
        return (pane, document)
    }

    @Test func commandSWhileMergingFlashesTheMergeHeaderAndWritesNothing() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let (pane, _) = try await conflictedPane(access: access, sandbox: sandbox, agent: "Rocket")
            pane.perform(.compare)
            let merge = try #require(pane.merge)
            await merge.settle()
            var beeps = 0

            await pane.saveFromMenu(beep: { beeps += 1 })

            #expect(merge.chrome.header.flashCount == 1)
            #expect(pane.banner.flashCount == 0)
            #expect(beeps == 0)
            #expect(access.writes.isEmpty)
            #expect(try sandbox.contents("a.txt") == Fixtures.theirs)
        }
    }

    @Test func compareIsOnlyOfferedOnAnAgentRow() async throws {
        try await withLeoFileSandbox(.local) { sandbox, access in
            let (plain, _) = try await conflictedPane(access: access, sandbox: sandbox, agent: nil)
            #expect(plain.shownBanner?.actions == [.keepMine, .takeAgents])
        }
        try await withLeoFileSandbox(.local) { sandbox, access in
            let (agent, _) = try await conflictedPane(access: access, sandbox: sandbox, agent: "Rocket")
            #expect(agent.shownBanner?.actions == [.compare, .keepMine, .takeAgents])
        }
    }

    @Test func reloadNoticeGoesWhenTheFileIsDeleted() async throws {
        try await LeoReloadFixture.run(LeoReloadFixture.numbered(10)) { fixture in
            var lines = LeoReloadFixture.numbered(10)
            lines[1] = "agent 1\n"
            try await fixture.agentWrites(lines)
            try #require(fixture.presenter.notice != nil)

            try FileManager.default.removeItem(atPath: fixture.path)
            #expect(await fixture.document.checkDisk() == .deleted)

            #expect(fixture.presenter.notice == nil)
        }
    }
}
