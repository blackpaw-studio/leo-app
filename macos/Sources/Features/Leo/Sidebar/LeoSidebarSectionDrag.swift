import AppKit
import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    /// A sidebar section being dragged to a new place (B-438). Declared in
    /// Info.plist; only this process can read it.
    static let leoSidebarSection = UTType(exportedAs: "studio.blackpaw.leo.sidebar-section")
}

/// B-438: the section drag this app started, if any. A drag carries a
/// one-off payload rather than the section's key, and a header takes a
/// drop only when the payload is the current drag's, so nothing dropped
/// from outside the app (or a drag that ended elsewhere) moves a section.
/// App-wide, like the order: a header can be dragged to another window's
/// sidebar.
@MainActor final class LeoSidebarSectionDrags {
    private var current: (payload: String, key: String)?

    var isDragging: Bool { current != nil }

    /// The section being dragged, for the drop target's highlight.
    var currentKey: String? { current?.key }

    /// Starts dragging `key`; returns the payload the drag carries.
    func begin(_ key: String) -> String {
        let payload = UUID().uuidString
        current = (payload, key)
        return payload
    }

    /// The dragged section, if `payload` is the current drag's.
    func draggedKey(forPayload payload: String) -> String? {
        current.flatMap { $0.payload == payload ? $0.key : nil }
    }

    func end() { current = nil }

    /// The drag session that carried `payload` is over, dropped or not. It
    /// clears the drag only if it is still the current one: a newer drag
    /// may have begun before an older session reports its end.
    func sessionEnded(payload: String) {
        guard current?.payload == payload else { return }
        end()
    }
}

/// What a section header's Move Up / Move Down and drag and drop do.
/// `visible` is the shown sections, top to bottom.
struct LeoSidebarSectionMover {
    let key: String
    let visible: [String]
    let drags: LeoSidebarSectionDrags
    /// Owns the header's presses: its drag, and its click.
    let controller: LeoSidebarDragController
    let move: (LeoSidebarSectionOrder.Direction) -> Void
    /// Drops the dragged section on this header: it takes this slot.
    let drop: (_ dragged: String) -> Void

    /// The header's drag: this section, through `controller`.
    var dragSource: LeoSidebarDragSource {
        LeoSidebarDragSource(controller: controller, item: .section(key: key))
    }

    func canMove(_ direction: LeoSidebarSectionOrder.Direction) -> Bool {
        LeoSidebarSectionOrder.canMove(key, direction, visible: visible)
    }

    /// Where a dragged section would land against this header: below it
    /// when it comes from above, else above it. Nil for itself.
    func landingEdge(of dragged: String) -> VerticalEdge? {
        guard dragged != key, let from = visible.firstIndex(of: dragged), let to = visible.firstIndex(of: key) else { return nil }
        return from < to ? .bottom : .top
    }
}

/// Move Up and Move Down, for a section header's context menu.
struct LeoSidebarSectionMoveItems: View {
    let mover: LeoSidebarSectionMover

    var body: some View {
        Button("Move Up") { mover.move(.up) }.disabled(!mover.canMove(.up))
        Button("Move Down") { mover.move(.down) }.disabled(!mover.canMove(.down))
    }
}

/// A section header as a drop target: a line shows where a section
/// dropped on it lands. The list doesn't reorder while a drag hovers, as
/// in Finder's sidebar.
private struct LeoSidebarSectionDropModifier: ViewModifier {
    let mover: LeoSidebarSectionMover
    @State private var landing: VerticalEdge?

    func body(content: Content) -> some View {
        content
            .onDrop(of: [.leoSidebarSection], delegate: LeoSidebarSectionDropDelegate(mover: mover, landing: $landing))
            .overlay(alignment: landing == .bottom ? .bottom : .top) {
                if landing != nil {
                    Rectangle().fill(Color.accentColor).frame(height: 2).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
    }
}

private struct LeoSidebarSectionDropDelegate: DropDelegate {
    let mover: LeoSidebarSectionMover
    @Binding var landing: VerticalEdge?

    func validateDrop(info: DropInfo) -> Bool {
        mover.drags.isDragging && info.hasItemsConforming(to: [.leoSidebarSection])
    }

    /// Where the current drag lands here, from the drag alone: `landing`
    /// only draws the line, and resets if SwiftUI rebuilds the header.
    private var edge: VerticalEdge? { mover.drags.currentKey.flatMap(mover.landingEdge(of:)) }

    func dropEntered(info: DropInfo) { landing = edge }

    func dropUpdated(info: DropInfo) -> DropProposal? {
        let edge = edge
        if landing != edge { landing = edge }
        return DropProposal(operation: edge == nil ? .forbidden : .move)
    }

    func dropExited(info: DropInfo) { landing = nil }

    func performDrop(info: DropInfo) -> Bool {
        let accepts = edge != nil
        landing = nil
        // The drag started in AppKit (`LeoSidebarDragController`), so its
        // payload is on the drag pasteboard now; read it before the session
        // ends the drag.
        guard accepts,
              let payload = LeoSidebarItemDrags.payload(on: NSPasteboard(name: .drag), types: [.leoSidebarSection]),
              let key = mover.drags.draggedKey(forPayload: payload) else { return false }
        mover.drags.end()
        let drop = mover.drop
        LeoSidebarItemDrags.afterDragSession { drop(key) }
        return true
    }
}

extension View {
    /// Makes a section header draggable and a drop target (B-438).
    func leoSidebarSectionDrag(_ mover: LeoSidebarSectionMover, click: @escaping () -> Void = {}) -> some View {
        leoSidebarSectionDragSource(mover, click: click).leoSidebarSectionDropTarget(mover)
    }

    /// Dragging this moves the section, and a click does `click`. A header
    /// whose title toggles it uses `LeoSidebarHeaderButton` for the title,
    /// inside this one: a `Button` here would also take the click.
    func leoSidebarSectionDragSource(_ mover: LeoSidebarSectionMover, click: @escaping () -> Void = {}) -> some View {
        background {
            LeoSidebarDragHandle(
                source: mover.dragSource,
                click: { _, _ in click() }
            )
            .accessibilityHidden(true)
        }
    }

    /// A section dragged onto this takes its section's slot.
    func leoSidebarSectionDropTarget(_ mover: LeoSidebarSectionMover) -> some View {
        modifier(LeoSidebarSectionDropModifier(mover: mover))
    }
}
