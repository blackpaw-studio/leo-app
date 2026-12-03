import Foundation
import LeoKit

/// The cell an Agents item is drawn with. An item that changes kind must be
/// reloaded, not reconfigured.
public enum AgentsCellKind: Equatable, Sendable {
    case row, compactRow, tile, chip, focusCard, helper
}

/// Maps the Agents blocks to the collection view's sections. Pure, so the
/// mapping is testable without a view. A Focus block becomes two sections: a
/// full-width card, then helpers that scroll sideways (an orthogonal section
/// can't share a layout section with a full-width cell).
public enum AgentsLayoutPlan {
    public enum Kind: Equatable, Sendable {
        case list, tiles, chips, focusHero, focusHelpers
    }

    public struct Section: Equatable, Sendable {
        public let id: AgentsListSection.ID
        public let kind: Kind
        public let cell: AgentsCellKind
        public let refs: [AgentRef]
        /// Whether the section carries the block's header.
        public let showsHeader: Bool
    }

    public static func sections(for blocks: [AgentsListSection]) -> [Section] {
        blocks.flatMap(sections(of:))
    }

    /// Section IDs to reload after a restyle. A reload names a section of the
    /// snapshot being applied, but only IDs present in both layouts are valid:
    /// a Focus block's helpers section is new (or gone) across a style change.
    public static func sectionReloads(
        previous: [Section], current: [Section], restyled: Set<AgentsListSection.ID>
    ) -> [AgentsListSection.ID] {
        let wanted = restyled.union(restyled.map(\.helpers))
        let before = Set(previous.map(\.id))
        return current.map(\.id).filter { wanted.contains($0) && before.contains($0) }
    }

    private static func sections(of block: AgentsListSection) -> [Section] {
        let daemonID = block.id.daemonID
        func refs(_ agents: [Agent]) -> [AgentRef] { agents.map { AgentRef(daemonID: daemonID, name: $0.name) } }
        func single(_ kind: Kind, _ cell: AgentsCellKind) -> [Section] {
            [Section(id: block.id, kind: kind, cell: cell, refs: refs(block.agents), showsHeader: block.header.hasContent)]
        }
        switch block.style {
        case .rows, .unknown: return single(.list, .row)
        case .compact: return single(.list, .compactRow)
        case .tiles: return single(.tiles, .tile)
        case .chips: return single(.chips, .chip)
        case .focus:
            let hero = Section(
                id: block.id, kind: .focusHero, cell: .focusCard, refs: refs(block.focus.map { [$0] } ?? []),
                showsHeader: block.header.hasContent
            )
            guard !block.helpers.isEmpty else { return [hero] }
            let helpers = Section(id: block.id.helpers, kind: .focusHelpers, cell: .helper, refs: refs(block.helpers), showsHeader: false)
            return [hero, helpers]
        }
    }
}
