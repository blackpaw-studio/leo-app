import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// After Keep Mine, a notice offers "Show Agent's Version": the read-only
/// text-pair diff of the agent's text (old) → your saved text (new).
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LeoKeepMineNoticeTests {
    private func conflictedPane(_ sandbox: LeoFileSandbox) async throws -> (pane: LeoEditorPaneViewController, document: LeoEditorDocument) {
        let model = LeoEditorPaneModel(makeAccess: { _ in LeoFileAccessor.local() })
        let pane = LeoEditorPaneViewController(model: model)
        pane.agentName = { "Rocket" }
        pane.loadViewIfNeeded()
        try await model.open(LeoEditorFileID(host: .local, path: try sandbox.file("a.txt", "one\n")))
        let document = try #require(model.document)
        document.edit("mine\n")
        try sandbox.file("a.txt", "theirs, longer\n")
        #expect(await document.checkDisk() == .conflict)
        return (pane, document)
    }

    @Test func showAgentsVersionOpensDiff() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, document) = try await conflictedPane(sandbox)
            #expect(pane.keepMineNotice.isHidden)

            await pane.keepMine()

            #expect(document.diskState == .inSync)
            #expect(pane.keepMineNotice.isHidden == false)
            #expect(pane.banner.isHidden)
            pane.keepMineNotice.showButton.performClick(nil)

            let pair = try #require(pane.textPair)
            #expect(pair.content.oldText == "theirs, longer\n")
            #expect(pair.content.newText == "mine\n")
            #expect(pair.content.title == "Rocket\u{2019}s version of a.txt")
            #expect(pane.keepMineNotice.isHidden, "the notice steps aside for the diff")
            pair.closeButton.performClick(nil)
            #expect(pane.textPair == nil)
            #expect(pane.keepMineNotice.isHidden == false, "Close puts the notice back")
        }
    }

    /// The notice is about the Keep Mine just made: the next edit clears it.
    @Test func theNoticeGoesWithTheNextEdit() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, document) = try await conflictedPane(sandbox)
            await pane.keepMine()
            #expect(pane.keepMineNotice.isHidden == false)

            document.edit("mine, more\n")

            await leoWaitUntil { pane.keepMineNotice.isHidden }
            #expect(pane.keepMineNotice.isHidden)
            #expect(document.theirsText == "theirs, longer\n", "kept until the tab closes")
        }
    }

    /// A Keep Mine that wrote nothing offers nothing to look at.
    @Test func noNoticeWhenKeepMineConflictsAgain() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, _) = try await conflictedPane(sandbox)
            try sandbox.file("a.txt", "theirs again, even longer\n")

            await pane.keepMine()

            #expect(pane.keepMineNotice.isHidden)
        }
    }

    /// Acceptance 4: the agent's version stays viewable until the tab closes,
    /// after the notice has gone (an edit, a reload notice, another tab):
    /// File ▸ Show Agent's Version opens the same diff.
    @Test func agentsVersionStaysViewableAfterTheNoticeGoes() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, document) = try await conflictedPane(sandbox)
            #expect(pane.canShowAgentsVersion == false, "nothing kept while the conflict is open")
            await pane.keepMine()
            document.edit("mine, more\n")
            await leoWaitUntil { pane.keepMineNotice.isHidden }
            pane.resetConflictPresentation()
            #expect(pane.keepMineNotice.isHidden)

            #expect(pane.canShowAgentsVersion)
            pane.showAgentsVersion()

            let pair = try #require(pane.textPair)
            #expect(pair.content.oldText == "theirs, longer\n")
            #expect(pair.content.newText == "mine\n", "your saved text, not the edit on top")
        }
    }

    /// Taking the agent's text leaves nothing to compare.
    @Test func noAgentsVersionToShowAfterTakeAgents() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, _) = try await conflictedPane(sandbox)

            await pane.takeAgents()

            #expect(pane.canShowAgentsVersion == false)
        }
    }
}
