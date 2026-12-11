import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The Changes model polls only while someone can see it: its tab in front, or its navigator in an open
/// browser, on the row the window shows. Anything that hides or shows either one re-decides.
@MainActor
struct LeoRowPaneChangesVisibilityTests {
    private static let plugin = LeoPluginViewRef(
        pluginID: "p", pluginName: "Plugin", viewID: "v", title: "View", sfSymbol: "star",
        agent: LeoPluginAgentRef(machine: "localhost", name: "alfred"))

    /// A row whose Changes model is open and whose agent is Working, so only visibility decides the poll.
    private func makePane() async -> (pane: LeoRowPane, model: LeoChangesModel, rig: LeoChangesRig) {
        let rig = LeoChangesRig(
            LeoFakeChangesSource { $0.lists[.allChanges] = LeoChangesFixtures.set([LeoChangesFixtures.listed("a.txt")]) })
        let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
        pane.changes = rig.model
        await rig.model.open()
        rig.working.send(true)
        return (pane, rig.model, rig)
    }

    @Test func aPluginViewInFrontStopsThePollAndClosingItResumesIt() async {
        let (pane, model, rig) = await makePane()
        defer { withExtendedLifetime(rig) {} }
        pane.showChanges()
        #expect(model.isPolling)

        pane.showPluginView(Self.plugin)
        #expect(!model.isPolling, "the plugin view hides the Changes tab")

        pane.closePluginView()
        #expect(model.isPolling, "the Changes tab is in front again")
    }

    @Test func frontingAPluginViewHidesChangesAndFrontingChangesShowsIt() async {
        let (pane, model, rig) = await makePane()
        defer { withExtendedLifetime(rig) {} }
        pane.showChanges()
        pane.showPluginView(Self.plugin)
        #expect(!model.isPolling)

        pane.showChanges()
        #expect(model.isPolling)

        pane.showPluginView(Self.plugin)
        pane.frontPluginView()
        #expect(!model.isPolling)
    }

    @Test func theNavigatorPollsOnlyWhileItsBrowserIsOpen() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let (pane, model, rig) = await makePane()
        defer { withExtendedLifetime(rig) {} }
            pane.setNavigatorMode(.changes)
            #expect(!model.isPolling, "no browser, no navigator")

            await pane.browser.open(LeoEditorAgentContext(host: .local, name: "alfred", workspace: sandbox.root))
            #expect(model.isPolling, "the navigator is on screen now")

            await pane.browser.close()
            #expect(!model.isPolling, "the browser closed with the navigator in it")
            await pane.release()
        }
    }

    @Test func aPaneBeingShownStartsItsChangesModelAndOneBeingHiddenDoesNot() async {
        let rig = LeoChangesRig(
            LeoFakeChangesSource { $0.lists[.allChanges] = LeoChangesFixtures.set([LeoChangesFixtures.listed("a.txt")]) }
        ) { $0.workspaceKnown = Just(true).eraseToAnyPublisher() }
        let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
        pane.setOnScreen(false)
        pane.changes = rig.model
        for _ in 0..<20 { await Task.yield() }
        #expect(rig.source.calls.isEmpty, "a row the window isn't showing reads nothing")

        pane.setOnScreen(true)
        await leoWaitUntil { rig.model.phase == .ready }

        #expect(rig.model.totals.fileCount == 1, "Files never opened")
    }
}
