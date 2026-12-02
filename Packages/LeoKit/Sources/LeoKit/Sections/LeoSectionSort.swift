import Foundation

/// How a user section orders its members (`sort` in `sidebar_layout`).
/// `manual` shows the stored `agents` order; the others derive the order
/// from agent state (`LeoAgentOrdering`) and never rewrite `agents`.
///
/// A mode this build doesn't know (added by a newer daemon) is kept as
/// `.unknown(raw)` so encoding sends it back unchanged and an older app can't
/// overwrite it; it displays as Manual (`effective`).
public enum LeoSectionSort: Codable, Equatable, Hashable, Sendable {
    case manual
    case name
    case activity
    case status
    case created
    case unknown(String)

    /// The modes a menu offers, in menu order.
    public static let selectable: [LeoSectionSort] = [.manual, .name, .activity, .status, .created]

    /// What orders the section: an unknown mode falls back to Manual.
    public var effective: LeoSectionSort {
        if case .unknown = self { return .manual }
        return self
    }

    public init(rawValue: String) {
        switch rawValue {
        case "manual": self = .manual
        case "name": self = .name
        case "activity": self = .activity
        case "status": self = .status
        case "created": self = .created
        default: self = .unknown(rawValue)
        }
    }

    public var rawValue: String {
        switch self {
        case .manual: "manual"
        case .name: "name"
        case .activity: "activity"
        case .status: "status"
        case .created: "created"
        case .unknown(let raw): raw
        }
    }

    public init(from decoder: any Decoder) throws {
        self.init(rawValue: try decoder.singleValueContainer().decode(String.self))
    }

    public func encode(to encoder: any Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }
}
