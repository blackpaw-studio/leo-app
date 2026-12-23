import AppKit
import SwiftUI
import Testing

@testable import Ghostty
@testable import LeoKit

/// The sidebar keeps the popover controller's slots: set when it appears, and
/// again after every model update.
@MainActor @Suite(.serialized, .timeLimit(.minutes(1)))
struct LeoDispatchPopoverSlotsTests {
    private func layout(_ density: LeoSectionDensity, rev: Int) -> LeoSectionLayout {
        LeoSectionLayout(rev: rev, sections: [LeoAgentSection(id: "s1", name: "S", density: density, agents: ["a"])])
    }

    @Test func theSidebarSetsTheSlotsOnAppearingAndKeepsThemCurrent() async throws {
        let agent = LeoAgentRow(host: .local, name: "a", template: nil, status: .running, activity: .idle, actionDetail: nil)
        let dispatch = LeoDispatch(id: "d1", name: "n", status: "running", callerAgent: "a", attachable: true)
        let model = LeoSidebarModel(
            snapshot: LeoSidebarSnapshot(
                rows: [agent], connectivity: .connected, generation: 1,
                dispatchChildren: ["a": [LeoDispatchNode(dispatch: dispatch, depth: 0)]],
                features: LeoDaemonFeatures(["dispatch_tree", "dispatch_attach"])
            ),
            preferencesStore: LeoInMemorySidebarPreferencesStore(.init(sectionsMigratedHosts: [.local]))
        )
        model.receiveSectionLayout(layout(.tiles, rev: 1), for: .local)
        let controller = LeoDispatchPopoverController()
        let window = NSWindow(
            contentRect: NSRect(x: 160, y: 160, width: 200, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = NSHostingView(rootView: Color.clear.leoDispatchPopover(
            controller, model: model, terminals: LeoWindowTerminals(), windowID: LeoWindowID(), shown: nil))
        window.orderFront(nil)
        defer { window.close() }

        try await settle { !controller.slots.isEmpty }
        #expect(controller.slots == model.dispatchGridSlots)
        #expect(!controller.slots.isEmpty)

        model.receiveSectionLayout(layout(.rows, rev: 2), for: .local)
        try await settle { controller.slots.isEmpty }
        #expect(controller.slots.isEmpty, "a Rows section has no slots")

        model.receiveSectionLayout(layout(.tiles, rev: 3), for: .local)
        try await settle { !controller.slots.isEmpty }
        #expect(controller.slots == model.dispatchGridSlots)
    }

    /// SwiftUI updates on a later turn; this gives up rather than hang.
    private func settle(_ condition: () -> Bool) async throws {
        let deadline = ContinuousClock.now + .seconds(3)
        while !condition(), ContinuousClock.now < deadline { try await Task.sleep(for: .milliseconds(20)) }
    }
}
