import SwiftUI
import LeoKit

private struct LeoDispatchPopoverKey: EnvironmentKey {
    static let defaultValue: LeoDispatchPopoverController? = nil
}

extension EnvironmentValues {
    /// The window's dispatch popover; nil where grids have none.
    var leoDispatchPopover: LeoDispatchPopoverController? {
        get { self[LeoDispatchPopoverKey.self] }
        set { self[LeoDispatchPopoverKey.self] = newValue }
    }
}

extension View {
    /// Wires the window's dispatch popover to the sidebar list; nothing without one.
    @ViewBuilder func leoDispatchPopover(
        _ controller: LeoDispatchPopoverController?, model: LeoSidebarModel, terminals: LeoWindowTerminals, windowID: LeoWindowID
    ) -> some View {
        if let controller {
            modifier(LeoDispatchPopoverModifier(controller: controller, model: model, terminals: terminals, windowID: windowID))
        } else {
            self
        }
    }

    /// Marks where `agent`'s grid member is.
    func leoDispatchAnchor(_ controller: LeoDispatchPopoverController?, agent: LeoAgentRow.ID) -> some View {
        background {
            if let controller { LeoDispatchPopoverAnchor(controller: controller, agent: agent).accessibilityHidden(true) }
        }
    }
}

private struct LeoDispatchPopoverModifier: ViewModifier {
    @ObservedObject var controller: LeoDispatchPopoverController
    @ObservedObject var model: LeoSidebarModel
    @ObservedObject var terminals: LeoWindowTerminals
    let windowID: LeoWindowID
    @Environment(\.leoAgentBrowserBadges) private var browserBadges

    func body(content: Content) -> some View {
        content
            .environment(\.leoDispatchPopover, controller)
            .background { LeoDispatchPopoverArea(controller: controller).accessibilityHidden(true) }
            .onAppear(perform: wire)
            .onChange(of: model.query) { _ in controller.dismiss() }
            .onChange(of: LeoSidebarSelection.drawnItem(model: model, terminals: terminals)) { _ in controller.selectionMoved() }
            .onChange(of: model.machineSections) { _ in controller.gridChanged() }
            // A dispatch can end without any section changing.
            .onChange(of: model.dispatchGridSlots) { _ in controller.gridChanged() }
            .onChange(of: controller.openAgent.map(model.openableDispatches)) { _ in controller.gridChanged() }
    }

    private func wire() {
        let (model, terminals, windowID, badges) = (model, terminals, windowID, browserBadges)
        controller.slots = { [weak model] in model?.dispatchGridSlots ?? [] }
        controller.content = { [weak controller, weak model] agent, windowHeight in
            guard let controller, let model else { return nil }
            let view = LeoDispatchPopoverContent(
                agent: agent, model: model, terminals: terminals, controller: controller, windowID: windowID, windowHeight: windowHeight
            )
            .environment(\.leoAgentBrowserBadges, badges)
            let hosting = NSHostingController(rootView: view)
            hosting.sizingOptions = [.preferredContentSize]
            return hosting
        }
        controller.openableRows = { [weak model] agent in model?.openableDispatches(under: agent) ?? [] }
        controller.activate = { [weak model] ref in model?.dispatchClicked(ref, from: windowID) ?? false }
        model.dragController.observePresses(controller)
    }
}
