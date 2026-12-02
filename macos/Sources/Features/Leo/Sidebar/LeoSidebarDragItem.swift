import UniformTypeIdentifiers

/// What a press on a sidebar row or header drags: an agent or a user
/// section (`LeoSidebarItemDrags`), or a top-level section such as a
/// machine or Terminals (`LeoSidebarSectionDrags`).
enum LeoSidebarDragItem: Equatable {
    case item(LeoSectionDrop.Dragged)
    case section(key: String)

    /// What the drag carries its payload as: only this kind's drop targets
    /// read it.
    var type: UTType {
        switch self {
        case .item(.agent): .leoSidebarAgent
        case .item(.section): .leoSidebarUserSection
        case .section: .leoSidebarSection
        }
    }
}
