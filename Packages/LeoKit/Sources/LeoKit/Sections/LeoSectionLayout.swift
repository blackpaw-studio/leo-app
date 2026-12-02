import Foundation

/// How a section draws its agents: today's two-line rows, or compact tiles.
public enum LeoSectionDensity: String, Codable, Equatable, Sendable, CaseIterable {
    case rows
    case tiles
}

/// One named, user-defined group of agents (`sidebar_layout`). `agents`
/// holds agent names in display order.
public struct LeoAgentSection: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    public let density: LeoSectionDensity
    /// How the section orders its members; `agents` stays the manual order.
    public let sort: LeoSectionSort
    public let agents: [String]

    public init(id: String, name: String, density: LeoSectionDensity, sort: LeoSectionSort = .manual, agents: [String] = []) {
        self.id = id
        self.name = name
        self.density = density
        self.sort = sort
        self.agents = agents
    }

    enum CodingKeys: String, CodingKey {
        case id, name, density, sort, agents
    }

    /// A daemon older than the sort field sends none: that reads as Manual.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(String.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        density = try c.decode(LeoSectionDensity.self, forKey: .density)
        sort = try c.decodeIfPresent(LeoSectionSort.self, forKey: .sort) ?? .manual
        agents = try c.decode([String].self, forKey: .agents)
    }
}

/// A daemon's sidebar layout: its revision and sections in display order.
/// An agent is in at most one section. Immutable; edits go through
/// `applying(_:)` and return a new layout.
public struct LeoSectionLayout: Codable, Equatable, Sendable {
    /// What a daemon that never stored a layout answers.
    public static let empty = LeoSectionLayout(rev: 0, sections: [])

    /// The SSE event name the daemon publishes after every stored change.
    public static let eventType = "sidebar_layout_changed"

    public let rev: Int
    public let sections: [LeoAgentSection]

    public init(rev: Int, sections: [LeoAgentSection]) {
        self.rev = rev
        self.sections = sections
    }

    /// The layout to hold after `incoming` arrives (an event or a fetch): the
    /// incoming one only when its `rev` is higher, else this one. Both apps
    /// route every received layout through this so a late or replayed event
    /// never regresses an optimistic or newer state.
    public func adopting(_ incoming: LeoSectionLayout) -> LeoSectionLayout {
        incoming.rev > rev ? incoming : self
    }

    public func section(containing name: String) -> LeoAgentSection? {
        sections.first { $0.agents.contains(name) }
    }
}

/// `PUT /sidebar/layout`'s request body.
public struct LeoSectionLayoutPutBody: Codable, Equatable, Sendable {
    public let baseRev: Int
    public let sections: [LeoAgentSection]

    public init(baseRev: Int, sections: [LeoAgentSection]) {
        self.baseRev = baseRev
        self.sections = sections
    }

    enum CodingKeys: String, CodingKey {
        case baseRev = "base_rev"
        case sections
    }
}
