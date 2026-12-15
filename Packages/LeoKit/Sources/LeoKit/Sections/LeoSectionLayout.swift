import Foundation

/// How a section draws its agents: today's two-line rows, or compact tiles.
public enum LeoSectionDensity: String, Codable, Equatable, Sendable, CaseIterable {
    case rows
    case tiles

    public var style: LeoSectionStyle {
        switch self {
        case .rows: .rows
        case .tiles: .tiles
        }
    }
}

/// One named, user-defined group of agents (`sidebar_layout`). `agents`
/// holds agent names in display order.
///
/// Two fields exist so the app never clobbers what another client stored:
/// `densityRaw` keeps a density this build doesn't know, and `styleRaw` is
/// nil when the daemon sent no `style` (an older daemon, which would answer a
/// PUT carrying one with 400). Both encode back exactly as read.
public struct LeoAgentSection: Codable, Equatable, Sendable, Identifiable {
    public let id: String
    public let name: String
    /// The density as the daemon stored it, known or not.
    let densityRaw: String
    /// The `style` field as the daemon sent it; nil when it sent none.
    let styleRaw: String?
    /// How the section orders its members; `agents` stays the manual order.
    public let sort: LeoSectionSort
    public let agents: [String]
    /// The `hide_stopped` field as the daemon sent it; nil when it sent none.
    let hideStopped: Bool?

    public init(id: String, name: String, density: LeoSectionDensity, styleRaw: String? = nil, sort: LeoSectionSort = .manual, hideStopped: Bool? = nil, agents: [String] = []) {
        self.init(id: id, name: name, densityRaw: density.rawValue, styleRaw: styleRaw, sort: sort, hideStopped: hideStopped, agents: agents)
    }

    init(id: String, name: String, densityRaw: String, styleRaw: String?, sort: LeoSectionSort, hideStopped: Bool? = nil, agents: [String]) {
        self.id = id
        self.name = name
        self.densityRaw = densityRaw
        self.styleRaw = styleRaw
        self.sort = sort
        self.hideStopped = hideStopped
        self.agents = agents
    }

    /// What older clients render; a density this build doesn't know reads as rows.
    public var density: LeoSectionDensity {
        LeoSectionDensity(rawValue: densityRaw) ?? .rows
    }

    /// This section with each optional field's presence taken from `daemon`'s
    /// copy: absent there clears it (an older daemon rejects the field), newly
    /// present takes the daemon's value, present on both keeps this one's.
    func reconcilingPresence(with daemon: LeoAgentSection) -> LeoAgentSection {
        LeoAgentSection(
            id: id, name: name, densityRaw: densityRaw, styleRaw: Self.reconciled(styleRaw, daemon: daemon.styleRaw),
            sort: sort, hideStopped: Self.reconciled(hideStopped, daemon: daemon.hideStopped), agents: agents
        )
    }

    private static func reconciled<Value>(_ held: Value?, daemon: Value?) -> Value? {
        guard held != nil, daemon != nil else { return daemon }
        return held
    }

    /// True when the daemon stores `style`, so a PUT may carry it.
    public var supportsStyle: Bool { styleRaw != nil }

    /// True when the daemon stores `hide_stopped`, so a PUT may carry it.
    public var supportsHideStopped: Bool { hideStopped != nil }

    /// True when the section hides its stopped agents.
    public var hidesStopped: Bool { hideStopped == true }

    /// What the section draws: a style this build knows wins; an empty or
    /// unknown one follows `density`.
    public var style: LeoSectionStyle {
        guard let styleRaw, !styleRaw.isEmpty else { return density.style }
        let stored = LeoSectionStyle(rawValue: styleRaw)
        if case .unknown = stored { return density.style }
        return stored
    }

    enum CodingKeys: String, CodingKey {
        case id, name, density, style, sort, agents
        case hideStopped = "hide_stopped"
    }

    /// A daemon older than the sort field sends none: that reads as Manual.
    /// Never throws on a density or style it doesn't know.
    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(
            id: c.decode(String.self, forKey: .id),
            name: c.decode(String.self, forKey: .name),
            densityRaw: c.decode(String.self, forKey: .density),
            styleRaw: c.decodeIfPresent(String.self, forKey: .style),
            sort: c.decodeIfPresent(LeoSectionSort.self, forKey: .sort) ?? .manual,
            hideStopped: c.decodeIfPresent(Bool.self, forKey: .hideStopped),
            agents: c.decode([String].self, forKey: .agents)
        )
    }

    /// `style` and `hide_stopped` are written only when the daemon sent them:
    /// an older daemon rejects the fields.
    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(id, forKey: .id)
        try c.encode(name, forKey: .name)
        try c.encode(densityRaw, forKey: .density)
        try c.encodeIfPresent(styleRaw, forKey: .style)
        try c.encode(sort, forKey: .sort)
        try c.encodeIfPresent(hideStopped, forKey: .hideStopped)
        try c.encode(agents, forKey: .agents)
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
    ///
    /// One exception, at an equal `rev`: the daemon bumps `rev` only when it
    /// stores something, so a leo upgrade or rollback answers the same `rev`
    /// with `style` or `hide_stopped` now present or now absent. This layout's
    /// content stays (an optimistic edit shares the `rev`), but each section's
    /// field *presence* follows the daemon, matched by id.
    public func adopting(_ incoming: LeoSectionLayout) -> LeoSectionLayout {
        if incoming.rev > rev { return incoming }
        guard incoming.rev == rev else { return self }
        let daemonSections = Dictionary(incoming.sections.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let reconciled = sections.map { held in
            daemonSections[held.id].map(held.reconcilingPresence(with:)) ?? held
        }
        return LeoSectionLayout(rev: rev, sections: reconciled)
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
