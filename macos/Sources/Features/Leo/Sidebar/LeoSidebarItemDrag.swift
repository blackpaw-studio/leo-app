import AppKit
import LeoKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// An agent being dragged to a section (or out of one). Declared in
    /// Info.plist; only this process can read it.
    static let leoSidebarAgent = UTType(exportedAs: "studio.blackpaw.leo.sidebar-agent")
    /// A user section's header being dragged to reorder the sections.
    static let leoSidebarUserSection = UTType(exportedAs: "studio.blackpaw.leo.sidebar-user-section")
}

/// The agent or user-section drag this app started, if any (modeled on
/// `LeoSidebarSectionDrags`): a drag carries a one-off payload, and a target
/// takes a drop only when the payload is the current drag's, so nothing from
/// outside the app moves an agent.
@MainActor final class LeoSidebarItemDrags {
    private var current: (payload: String, dragged: LeoSectionDrop.Dragged)?
    private let schedule: (@escaping @MainActor () -> Void) -> Void

    init(schedule: @escaping (@escaping @MainActor () -> Void) -> Void = LeoSidebarItemDrags.afterDragSession) {
        self.schedule = schedule
    }

    /// Runs `work` once the drag session is over. A drop edits the layout and
    /// the list reorders; a main-queue hop (a `Task`) still runs inside the
    /// session's event-tracking loop, so the list changes under the drag that is
    /// ending. The default run-loop mode only runs after that loop exits.
    static func afterDragSession(_ work: @escaping @MainActor () -> Void) {
        RunLoop.main.perform(inModes: [.default]) { MainActor.assumeIsolated { work() } }
    }

    /// A drop's payload arrived: ends the drag and runs `perform` for it, if
    /// the payload is the current drag's.
    func commit(payload: String?, perform: @escaping (LeoSectionDrop.Dragged) -> Void) {
        guard let payload, let dragged = dragged(forPayload: payload) else { return }
        end()
        schedule { perform(dragged) }
    }

    var currentItem: LeoSectionDrop.Dragged? { current?.dragged }

    /// Starts dragging `dragged`; returns the payload the drag carries.
    func begin(_ dragged: LeoSectionDrop.Dragged) -> String {
        let payload = UUID().uuidString
        current = (payload, dragged)
        return payload
    }

    func dragged(forPayload payload: String) -> LeoSectionDrop.Dragged? {
        current.flatMap { $0.payload == payload ? $0.dragged : nil }
    }

    func end() { current = nil }

    /// What a drag of `dragged` carries, as `type`.
    func provider(for dragged: LeoSectionDrop.Dragged, type: UTType) -> NSItemProvider {
        let payload = Data(begin(dragged).utf8)
        let provider = NSItemProvider()
        provider.registerDataRepresentation(forTypeIdentifier: type.identifier, visibility: .ownProcess) { completion in
            completion(payload, nil)
            return nil
        }
        return provider
    }
}

private struct LeoItemDropDelegate: DropDelegate {
    let drags: LeoSidebarItemDrags
    let types: [UTType]
    /// Whether dropping the current drag here would do anything.
    let accepts: (LeoSectionDrop.Dragged) -> Bool
    let perform: (LeoSectionDrop.Dragged) -> Void
    @Binding var isTargeted: Bool

    private var accepted: Bool { drags.currentItem.map(accepts) ?? false }

    func validateDrop(info: DropInfo) -> Bool { accepted && info.hasItemsConforming(to: types) }

    func dropEntered(info: DropInfo) { isTargeted = accepted }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: accepted ? .move : .forbidden) }

    func dropExited(info: DropInfo) { isTargeted = false }

    func performDrop(info: DropInfo) -> Bool {
        isTargeted = false
        guard accepted, let provider = types.lazy.compactMap({ info.itemProviders(for: [$0]).first }).first else { return false }
        let drags = drags
        let perform = perform
        let identifier = types.first { provider.hasItemConformingToTypeIdentifier($0.identifier) }?.identifier ?? types[0].identifier
        _ = provider.loadDataRepresentation(forTypeIdentifier: identifier) { data, _ in
            let payload = data.flatMap { String(data: $0, encoding: .utf8) }
            Task { @MainActor in drags.commit(payload: payload, perform: perform) }
        }
        return true
    }
}

private struct LeoItemDropModifier: ViewModifier {
    let drags: LeoSidebarItemDrags
    let types: [UTType]
    let accepts: (LeoSectionDrop.Dragged) -> Bool
    let perform: (LeoSectionDrop.Dragged) -> Void
    @State private var isTargeted = false

    func body(content: Content) -> some View {
        content
            .onDrop(of: types, delegate: LeoItemDropDelegate(
                drags: drags, types: types, accepts: accepts, perform: perform, isTargeted: $isTargeted
            ))
            .overlay(alignment: .top) {
                if isTargeted {
                    Rectangle().fill(Color.accentColor).frame(height: 2).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }
}

extension View {
    /// Dragging this carries `dragged`, as `type`.
    func leoItemDragSource(_ dragged: LeoSectionDrop.Dragged, type: UTType, drags: LeoSidebarItemDrags) -> some View {
        onDrag { drags.provider(for: dragged, type: type) }
    }

    /// Takes a drop of an in-app drag of `types` that `accepts`; a line shows it lands here.
    func leoItemDropTarget(
        types: [UTType], drags: LeoSidebarItemDrags, accepts: @escaping (LeoSectionDrop.Dragged) -> Bool,
        perform: @escaping (LeoSectionDrop.Dragged) -> Void
    ) -> some View {
        modifier(LeoItemDropModifier(drags: drags, types: types, accepts: accepts, perform: perform))
    }
}
