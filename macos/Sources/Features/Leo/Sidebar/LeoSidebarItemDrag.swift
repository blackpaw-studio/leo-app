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

    /// What a target that `accepts` answers on each move of the drag over
    /// it: decided by the current drag alone, never by the target view's
    /// state, which SwiftUI resets when it rebuilds the row mid-hover.
    func dropOperation(accepts: (LeoSectionDrop.Dragged) -> Bool) -> DropOperation {
        currentItem.map(accepts) == true ? .move : .forbidden
    }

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
}

private struct LeoItemDropDelegate: DropDelegate {
    let drags: LeoSidebarItemDrags
    let types: [UTType]
    /// Whether dropping the current drag here would do anything.
    let accepts: (LeoSectionDrop.Dragged) -> Bool
    let perform: (LeoSectionDrop.Dragged) -> Void
    /// Shows the insert line only. Whether the drop lands is the drag's
    /// call (`dropOperation`): this resets if SwiftUI rebuilds the row.
    @Binding var isTargeted: Bool

    private var accepted: Bool { drags.dropOperation(accepts: accepts) == .move }

    func validateDrop(info: DropInfo) -> Bool { info.hasItemsConforming(to: types) && drags.currentItem != nil }

    func dropEntered(info: DropInfo) { isTargeted = accepted }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let operation = drags.dropOperation(accepts: accepts)
        // A rebuilt row lost its line: put it back.
        if isTargeted != (operation == .move) { isTargeted = operation == .move }
        return DropProposal(operation: operation)
    }

    func dropExited(info: DropInfo) { isTargeted = false }

    func performDrop(info: DropInfo) -> Bool {
        defer { isTargeted = false }
        // Agent and user-section drags start in AppKit
        // (`LeoSidebarDragController`), so the payload is on the drag
        // pasteboard now.
        guard accepted,
              let payload = LeoSidebarItemDrags.payload(on: NSPasteboard(name: .drag), types: types) else { return false }
        drags.commit(payload: payload, perform: perform)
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
