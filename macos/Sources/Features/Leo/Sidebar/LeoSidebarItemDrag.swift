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

    /// The drag session that carried `payload` is over, dropped or not. It
    /// clears the drag only if it is still the current one: a newer drag
    /// may have begun before an older session reports its end.
    func sessionEnded(payload: String) {
        guard current?.payload == payload else { return }
        end()
    }

    /// What an AppKit drag session carries: only `payload`, as `type`.
    func pasteboardItem(payload: String, type: UTType) -> NSPasteboardItem {
        let item = NSPasteboardItem()
        item.setString(payload, forType: NSPasteboard.PasteboardType(type.identifier))
        return item
    }

    /// The payload a drag put on `pasteboard` as the first of `types` it
    /// has. Read at once, while the drop is still being performed: an
    /// asynchronous load can land after the session ended the drag.
    static func payload(on pasteboard: NSPasteboard, types: [UTType]) -> String? {
        types.lazy.compactMap { pasteboard.string(forType: NSPasteboard.PasteboardType($0.identifier)) }.first
    }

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
    /// Whether this target takes the current drag: worked out once as the
    /// drag enters, then reused on every move over it.
    @Binding var isTargeted: Bool

    private var accepted: Bool { drags.currentItem.map(accepts) ?? false }

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: types) && drags.currentItem != nil }

    func dropEntered(info: DropInfo) { isTargeted = accepted }

    func dropUpdated(info: DropInfo) -> DropProposal? { DropProposal(operation: isTargeted ? .move : .forbidden) }

    func dropExited(info: DropInfo) { isTargeted = false }

    func performDrop(info: DropInfo) -> Bool {
        defer { isTargeted = false }
        guard isTargeted || accepted else { return false }
        // An agent drag starts in AppKit and its payload is on the drag
        // pasteboard now; a section header's SwiftUI drag only promises it.
        if let payload = LeoSidebarItemDrags.payload(on: NSPasteboard(name: .drag), types: types.filter { $0 == .leoSidebarAgent }) {
            drags.commit(payload: payload, perform: perform)
            return true
        }
        guard let provider = types.lazy.compactMap({ info.itemProviders(for: [$0]).first }).first else { return false }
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
    /// Takes a drop of an in-app drag of `types` that `accepts`; a line shows it lands here.
    func leoItemDropTarget(
        types: [UTType], drags: LeoSidebarItemDrags, accepts: @escaping (LeoSectionDrop.Dragged) -> Bool,
        perform: @escaping (LeoSectionDrop.Dragged) -> Void
    ) -> some View {
        modifier(LeoItemDropModifier(drags: drags, types: types, accepts: accepts, perform: perform))
    }
}
