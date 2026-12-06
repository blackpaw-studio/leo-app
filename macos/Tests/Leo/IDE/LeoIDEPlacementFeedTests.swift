import Combine
import Testing

@testable import Ghostty
@testable import LeoKit

/// Where the window's row sits, from what's on screen: Files open on an
/// agent row puts it in the IDE layout the store names (step 13b).
@MainActor
struct LeoIDEPlacementFeedTests {
    private static let agentRow = LeoRowKey.agent(LeoAgentIdentity(host: .local, name: "alpha"))

    @Test func placementFollowsFilesTheRowAndTheLayout() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let panes = LeoRowPanes(makeAccess: { _ in LeoFileAccessor.local() }, confirm: { _, _ in .cancel })
            panes.activate(Self.agentRow)
            let layout = LeoIDELayoutStore(defaults: nil)
            var received: [LeoIDEPlacement] = []
            let subscription = LeoIDEPlacementFeed.placements(panes: panes, layout: layout).sink { received.append($0) }
            defer { subscription.cancel() }

            await panes.active.browser.open(LeoEditorAgentContext(host: .local, name: "alpha", workspace: sandbox.root))
            await drainMainQueue()
            layout.set(.split)
            await drainMainQueue()
            panes.activate(.startScreen)
            await drainMainQueue()
            panes.activate(Self.agentRow)
            await drainMainQueue()
            await panes.active.browser.close()
            await drainMainQueue()

            #expect(received == [.classic, .dock, .split, .classic, .split, .classic])
        }
    }
}
