import AppKit
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

/// The real popover content in the real panel: the panel is as tall as what it
/// shows, also after the list changes while it is open.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1)))
struct LeoDispatchPanelSizeTests {
    @Test func foldingNestedDispatchesShrinksThePanelAndUnfoldingGrowsItBack() async throws {
        let agent = LeoAgentRow(host: .local, name: "a", template: nil, status: .running, activity: .idle, actionDetail: nil)
        let nodes = (1 ... 3).map { index in
            let dispatch = LeoDispatch(id: "d\(index)", name: "run \(index)", status: "running", callerAgent: "a", attachable: true)
            return LeoDispatchNode(dispatch: dispatch, depth: index == 2 ? 1 : 0)
        }
        let model = LeoSidebarModel(snapshot: LeoSidebarSnapshot(
            rows: [agent], connectivity: .connected, generation: 1, dispatchChildren: ["a": nodes],
            features: LeoDaemonFeatures(["dispatch_tree", "dispatch_attach"])
        ))
        let window = NSWindow(
            contentRect: NSRect(x: 160, y: 160, width: 400, height: 500), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let anchor = NSView(frame: NSRect(x: 10, y: 230, width: 40, height: 40))
        window.contentView?.addSubview(anchor)
        window.orderFront(nil)
        let presenter = LeoDispatchPanelPresenter()
        defer {
            presenter.close()
            window.close()
        }
        let hosting = NSHostingController(rootView: LeoDispatchPopoverContent(
            agent: agent.id, model: model, terminals: LeoWindowTerminals(),
            controller: LeoDispatchPopoverController(presenter: presenter), windowID: LeoWindowID(), windowHeight: 600))
        hosting.sizingOptions = [.preferredContentSize]
        try #require(presenter.show(hosting, from: anchor))
        func height() -> CGFloat { presenter.frame?.height ?? 0 }
        try await settle { height() > 0 }
        let unfolded = height()

        model.toggleDispatchCollapsed(LeoDispatchRef(host: .local, id: "d1"))
        try await settle { height() < unfolded }
        #expect(height() < unfolded, "one row fewer, so a shorter panel")

        model.toggleDispatchCollapsed(LeoDispatchRef(host: .local, id: "d1"))
        try await settle { height() == unfolded }
        #expect(height() == unfolded)
    }

    /// SwiftUI lays out on a later turn; this gives up rather than hang.
    private func settle(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
    }
}
