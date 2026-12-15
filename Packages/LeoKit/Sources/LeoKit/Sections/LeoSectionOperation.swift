import Foundation

/// One edit to a layout. Pure: `LeoSectionLayout.applying(_:)` returns the
/// edited layout, so the writer can re-apply the same edit to a newer one.
public enum LeoSectionOperation: Equatable, Sendable {
    /// Puts the agent in a section (leaving any other). `index` is an offset
    /// in the target's member list *before* the move, as SwiftUI `onMove` and
    /// `NSTableView` drops report it, so a downward move within a section
    /// lands where it was dropped. Clamped to the list; nil appends.
    case moveAgent(String, toSection: String, index: Int?)
    /// Takes the agent out of its section.
    case removeAgent(String)
    /// Adds a section holding `agents`, taken from their current sections.
    case create(id: String, name: String, density: LeoSectionDensity, agents: [String], index: Int?)
    case rename(id: String, name: String)
    /// Sets the style and the density older clients render for it. On a
    /// daemon that stores no `style`, only Rows and Tiles are allowed and they
    /// change the density alone (`styleUnsupported` otherwise).
    case setStyle(id: String, LeoSectionStyle)
    /// Changes how the section orders its members. `agents` (the manual
    /// order) is untouched, so switching back to Manual restores it.
    case setSort(id: String, LeoSectionSort)
    /// Hides (or shows) the section's stopped agents. Needs a daemon that
    /// stores `hide_stopped` (`hideStoppedUnsupported` otherwise).
    case setHideStopped(id: String, Bool)
    /// Makes `agent` the section's focus agent: first in its stored order,
    /// taken from its current section if another. `sort` is untouched.
    case makeFocus(id: String, agent: String)
    /// A drop inside a section shown in a derived order: the section becomes
    /// Manual with `agents` = `shown` with `agent` moved to `toIndex` (an
    /// offset in `shown` before the move, as `moveAgent`). Stored members not
    /// in `shown` (Needs You agents the sidebar lifts out, or since-deleted
    /// agents) follow in their stored order so a drop never evicts them.
    case reorderSorted(id: String, agent: String, toIndex: Int, shown: [String])
    /// `toIndex` is an offset in the section list before the move (same rule
    /// as `moveAgent`), clamped to it.
    case moveSection(id: String, toIndex: Int)
    /// Drops the section; its agents fall back to the automatic groups.
    case delete(id: String)
}

extension LeoSectionLayout {
    /// The layout after `op`, validated against the daemon's limits. `rev`
    /// is unchanged: only the daemon bumps it.
    public func applying(_ op: LeoSectionOperation) throws(LeoSectionError) -> LeoSectionLayout {
        let next: [LeoAgentSection]
        switch op {
        case .moveAgent(let agent, let id, let index):
            guard sections.contains(where: { $0.id == id }) else { throw .sectionMissing(id) }
            next = sections.map { section in
                let others = section.agents.filter { $0 != agent }
                guard section.id == id else { return section.with(agents: others) }
                let adjusted = Self.postRemovalIndex(index, in: section.agents, of: agent)
                return section.with(agents: others.inserting(agent, at: adjusted))
            }
        case .removeAgent(let agent):
            next = sections.map { $0.with(agents: $0.agents.filter { $0 != agent }) }
        case .create(let id, let name, let density, let agents, let index):
            let members = agents.uniqued()
            let taken = Set(members)
            // A new section inherits style support so its menu works before the round-trip.
            let inheritedStyle = sections.contains { $0.supportsStyle } ? "" : nil
            let inheritedHide: Bool? = sections.contains { $0.supportsHideStopped } ? false : nil
            let created = LeoAgentSection(id: id, name: name.trimmed, density: density, styleRaw: inheritedStyle, hideStopped: inheritedHide, agents: members)
            next = sections.map { $0.with(agents: $0.agents.filter { !taken.contains($0) }) }.inserting(created, at: index)
        case .rename(let id, let name):
            next = try replacing(id) { $0.with(name: name.trimmed) }
        case .setStyle(let id, let style):
            guard let target = sections.first(where: { $0.id == id }) else { throw .sectionMissing(id) }
            guard target.supportsStyle || !style.needsDaemonSupport else { throw .styleUnsupported }
            next = try replacing(id) { $0.with(style: style) }
        case .setHideStopped(let id, let hide):
            guard let target = sections.first(where: { $0.id == id }) else { throw .sectionMissing(id) }
            guard target.supportsHideStopped else { throw .hideStoppedUnsupported }
            next = try replacing(id) { $0.with(hideStopped: hide) }
        case .makeFocus(let id, let agent):
            guard sections.contains(where: { $0.id == id }) else { throw .sectionMissing(id) }
            next = sections.map { section in
                let others = section.agents.filter { $0 != agent }
                return section.with(agents: section.id == id ? [agent] + others : others)
            }
        case .setSort(let id, let sort):
            next = try replacing(id) { $0.with(sort: sort) }
        case .reorderSorted(let id, let agent, let index, let shown):
            guard let target = sections.first(where: { $0.id == id }) else { throw .sectionMissing(id) }
            let members = Self.droppedOrder(shown: shown, agent: agent, index: index, stored: target.agents)
            let taken = Set(members)
            next = sections.map { $0.id == id ? $0.with(sort: .manual, agents: members) : $0.with(agents: $0.agents.filter { !taken.contains($0) }) }
        case .moveSection(let id, let index):
            guard let section = sections.first(where: { $0.id == id }) else { throw .sectionMissing(id) }
            let adjusted = Self.postRemovalIndex(index, in: sections.map(\.id), of: id)
            next = sections.filter { $0.id != id }.inserting(section, at: adjusted)
        case .delete(let id):
            guard sections.contains(where: { $0.id == id }) else { throw .sectionMissing(id) }
            next = sections.filter { $0.id != id }
        }
        let result = LeoSectionLayout(rev: rev, sections: next)
        try result.validated()
        return result
    }

    /// Throws the first rule the daemon would answer `invalid_layout` for.
    public func validated() throws(LeoSectionError) {
        guard sections.count <= LeoSectionLimits.maxSections else { throw .tooManySections }
        var ids = Set<String>()
        var agents = Set<String>()
        var agentCount = 0
        for section in sections {
            guard UUID(uuidString: section.id) != nil else { throw .invalidID(section.id) }
            guard ids.insert(section.id).inserted else { throw .duplicateID(section.id) }
            guard LeoSectionLimits.nameLength.contains(section.name.trimmed.unicodeScalars.count) else { throw .invalidName }
            for agent in section.agents {
                guard !agent.isEmpty else { throw .emptyAgentName }
                guard agents.insert(agent).inserted else { throw .duplicateAgent(agent) }
                agentCount += 1
            }
        }
        guard agentCount <= LeoSectionLimits.maxAgents else { throw .tooManyAgents }
    }

    /// `shown` with `agent` moved to `index`, then the stored members it doesn't list.
    private static func droppedOrder(shown: [String], agent: String, index: Int, stored: [String]) -> [String] {
        let listed = shown.uniqued()
        let moved = listed.filter { $0 != agent }.inserting(agent, at: postRemovalIndex(index, in: listed, of: agent))
        let placed = Set(moved)
        return moved + stored.filter { !placed.contains($0) }
    }

    /// A pre-removal drop offset turned into the offset to insert at once the
    /// moved element is out of `list`: offsets past its old position shift up by one.
    private static func postRemovalIndex<Element: Equatable>(_ offset: Int?, in list: [Element], of element: Element) -> Int? {
        guard let offset else { return nil }
        let clamped = Swift.min(Swift.max(offset, 0), list.count)
        guard let current = list.firstIndex(of: element), current < clamped else { return clamped }
        return clamped - 1
    }

    private func replacing(_ id: String, _ change: (LeoAgentSection) -> LeoAgentSection) throws(LeoSectionError) -> [LeoAgentSection] {
        guard sections.contains(where: { $0.id == id }) else { throw .sectionMissing(id) }
        return sections.map { $0.id == id ? change($0) : $0 }
    }
}

extension LeoAgentSection {
    /// A copy with the given fields replaced. Raw density, style and
    /// hide-stopped carry over untouched so an edit never rewrites what
    /// another client stored.
    func with(name: String? = nil, sort: LeoSectionSort? = nil, agents: [String]? = nil) -> LeoAgentSection {
        LeoAgentSection(id: id, name: name ?? self.name, densityRaw: densityRaw, styleRaw: styleRaw, sort: sort ?? self.sort, hideStopped: hideStopped, agents: agents ?? self.agents)
    }

    /// A copy with the hide-stopped flag set; the caller checked support.
    func with(hideStopped: Bool) -> LeoAgentSection {
        LeoAgentSection(id: id, name: name, densityRaw: densityRaw, styleRaw: styleRaw, sort: sort, hideStopped: hideStopped, agents: agents)
    }

    /// A copy showing `style`: writes the fallback density, and the stored
    /// style only when the daemon sent the field (nil stays nil).
    func with(style: LeoSectionStyle) -> LeoAgentSection {
        LeoAgentSection(id: id, name: name, densityRaw: style.fallbackDensity.rawValue, styleRaw: supportsStyle ? style.storedValue : nil, sort: sort, hideStopped: hideStopped, agents: agents)
    }
}

extension Array {
    /// A copy with `element` inserted at `index`, clamped to the bounds; nil appends.
    func inserting(_ element: Element, at index: Int?) -> [Element] {
        var copy = self
        copy.insert(element, at: Swift.min(Swift.max(index ?? count, 0), count))
        return copy
    }
}

extension Array where Element: Hashable {
    func uniqued() -> [Element] {
        var seen = Set<Element>()
        return filter { seen.insert($0).inserted }
    }
}

extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
}
