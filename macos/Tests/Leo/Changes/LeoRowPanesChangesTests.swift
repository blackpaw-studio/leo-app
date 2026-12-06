import AppKit
import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A row owns one Changes model for as long as it has a pane.
@MainActor
struct LeoRowPanesChangesTests {
    private let agentA = LeoRowKey.agent(LeoAgentIdentity(host: .local, name: "alpha"))
    private let agentB = LeoRowKey.agent(LeoAgentIdentity(host: .local, name: "beta"))

    @MainActor private final class Factory {
        var made: [LeoRowKey] = []
        var models: [LeoChangesModel] = []
        let rig = LeoChangesRig(LeoFakeChangesSource())

        func make(_ key: LeoRowKey, _ pane: LeoRowPane) -> LeoChangesModel? {
            guard key != .startScreen else { return nil }
            made.append(key)
            let model = rig.makeModel()
            models.append(model)
            return model
        }
    }

    private func makePanes(_ factory: Factory) -> LeoRowPanes {
        let panes = LeoRowPanes(makeAccess: { _ in LeoFileAccessor.local() }, confirm: { _, _ in .cancel })
        panes.makeChangesModel = { factory.make($0, $1) }
        return panes
    }

    @Test func eachRowGetsItsOwnModelOnceAndTheStartScreenGetsNone() {
        let factory = Factory()
        let panes = makePanes(factory)

        let a = panes.pane(for: agentA)
        let b = panes.pane(for: agentB)

        #expect(a.changes != nil)
        #expect(a.changes !== b.changes)
        #expect(panes.pane(for: agentA).changes === a.changes)
        #expect(factory.made == [agentA, agentB])
        #expect(panes.existingPane(for: .startScreen)?.changes == nil)
    }

    @Test func panesMadeBeforeTheFactoryIsWiredGetTheirModelWhenItIs() {
        let factory = Factory()
        let panes = LeoRowPanes(makeAccess: { _ in LeoFileAccessor.local() }, confirm: { _, _ in .cancel })
        let early = panes.pane(for: agentA)
        #expect(early.changes == nil)

        panes.makeChangesModel = { factory.make($0, $1) }

        #expect(early.changes === factory.models.first)
        #expect(factory.made == [agentA])
    }

    @Test func releasingAPaneStopsItsModel() async {
        let factory = Factory()
        let panes = makePanes(factory)
        let pane = panes.pane(for: agentA)
        let model = pane.changes
        await model?.open()
        model?.setVisible(true)
        factory.rig.working.send(true)
        await leoWaitUntil { factory.rig.sleeper.pending == 1 }

        await pane.release()

        await leoWaitUntil { factory.rig.sleeper.pending == 0 }
        #expect(factory.rig.sleeper.pending == 0)
    }

    @Test func anAgentRowsChangesTabShowsTheDiff() throws {
        let panes = makePanes(Factory())
        let pane = panes.pane(for: agentA)
        let model = try #require(pane.changes)

        #expect(pane.changesContent(for: model) is LeoChangesDiffHostViewController)
    }

    @Test func theChangesContentIsMadeOncePerRow() throws {
        let panes = makePanes(Factory())
        let pane = panes.pane(for: agentA)
        let model = try #require(pane.changes)

        #expect(pane.changesContent(for: model) === pane.changesContent(for: model))
    }

    @Test func releasingAPaneClosesItsChangesContent() async throws {
        let panes = makePanes(Factory())
        let pane = panes.pane(for: agentA)
        let model = try #require(pane.changes)
        let content = LeoClosingChangesContent()
        pane.makeChangesContent = { _ in content }
        _ = pane.changesContent(for: model)

        await pane.release()

        #expect(content.closeCount == 1)
    }
}

/// Changes tab content that counts how often it was closed.
private final class LeoClosingChangesContent: NSViewController, LeoChangesTabContent {
    private(set) var closeCount = 0
    func close() async { closeCount += 1 }
}
