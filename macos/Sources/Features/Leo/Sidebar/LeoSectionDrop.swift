import LeoKit

/// What dropping an agent or a user-section header means for a host's
/// layout. Pure; the drag and drop views only say what was dropped where.
enum LeoSectionDrop {
    enum Dragged: Equatable {
        case agent(LeoAgentRow.ID)
        case section(host: LeoHostID, id: String)
    }

    enum Target: Equatable {
        /// On the agent at `index` of a user section's members (a row or a tile).
        case member(host: LeoHostID, sectionID: String, index: Int)
        /// On a user section's header.
        case sectionHeader(host: LeoHostID, sectionID: String)
        /// On an automatic group (Running, Stopped…): the agent leaves its section.
        case automaticGroup(host: LeoHostID)
    }

    /// The edit a drop makes, or nil when it does nothing: no layout, another
    /// machine's agent (moving between machines stays with Move To), an
    /// unknown section, or a drop that changes nothing. A drop on a row or
    /// header takes that slot: below it when the dragged one comes from above.
    static func operation(dragged: Dragged, target: Target, layout: LeoSectionLayout?) -> LeoSectionOperation? {
        guard let layout else { return nil }
        switch (dragged, target) {
        case (.agent(let id), .member(let host, let sectionID, let index)):
            guard id.host == host, let section = layout.sections.first(where: { $0.id == sectionID }) else { return nil }
            let from = section.agents.firstIndex(of: id.name)
            return .moveAgent(id.name, toSection: sectionID, index: from.map { $0 < index } == true ? index + 1 : index)
        case (.agent(let id), .sectionHeader(let host, let sectionID)):
            guard id.host == host, layout.sections.contains(where: { $0.id == sectionID }) else { return nil }
            return .moveAgent(id.name, toSection: sectionID, index: nil)
        case (.agent(let id), .automaticGroup(let host)):
            guard id.host == host, layout.section(containing: id.name) != nil else { return nil }
            return .removeAgent(id.name)
        case (.section(let host, let id), .sectionHeader(let targetHost, let targetID)):
            let ids = layout.sections.map(\.id)
            guard host == targetHost, id != targetID, let from = ids.firstIndex(of: id), let to = ids.firstIndex(of: targetID) else { return nil }
            return .moveSection(id: id, toIndex: from < to ? to + 1 : to)
        default:
            return nil
        }
    }
}
