import Foundation

/// How a section draws its members (`style` in `sidebar_layout`, with
/// `density` as the fallback older clients render). Rows and Tiles are the
/// original densities and are stored as an empty `style`; the rest are named.
///
/// A style this build doesn't know (added by a newer client) is kept as
/// `.unknown(raw)` so its raw value round-trips; a section displays it as its
/// density (see `LeoAgentSection.style`).
public enum LeoSectionStyle: Equatable, Hashable, Sendable {
    case rows
    case compact
    case tiles
    case chips
    case focus
    case unknown(String)

    /// The styles a menu offers, in menu order.
    public static let selectable: [LeoSectionStyle] = [.rows, .compact, .tiles, .chips, .focus]

    /// How the sidebar lays the section out, whatever it draws per member.
    public enum LayoutKind: Equatable, Sendable {
        case list
        case grid
    }

    public init(rawValue: String) {
        switch rawValue {
        case "rows": self = .rows
        case "compact": self = .compact
        case "tiles": self = .tiles
        case "chips": self = .chips
        case "focus": self = .focus
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .rows: "rows"
        case .compact: "compact"
        case .tiles: "tiles"
        case .chips: "chips"
        case .focus: "focus"
        case .unknown(let raw): raw
        }
    }

    public var layoutKind: LayoutKind {
        switch self {
        case .rows, .compact, .unknown: .list
        case .tiles, .chips, .focus: .grid
        }
    }

    /// The density an older client renders for this style.
    public var fallbackDensity: LeoSectionDensity {
        switch self {
        case .rows, .compact, .unknown: .rows
        case .tiles, .chips, .focus: .tiles
        }
    }

    /// What goes in the `style` field: nothing for the two original densities.
    public var storedValue: String {
        switch self {
        case .rows, .tiles: ""
        default: rawValue
        }
    }

    /// True when choosing this style requires a daemon that stores `style`.
    public var needsDaemonSupport: Bool {
        switch self {
        case .rows, .tiles: false
        default: true
        }
    }
}
