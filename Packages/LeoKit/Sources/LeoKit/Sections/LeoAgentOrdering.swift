import Foundation

/// An agent's place in the Status order, most urgent first.
public enum LeoAgentSortStatus: Int, Comparable, Sendable {
    case needsYou
    case working
    case runningOrIdle
    case stopped

    public static func < (lhs: Self, rhs: Self) -> Bool { lhs.rawValue < rhs.rawValue }
}

/// Everything the section orderings read about one agent. The apps build it
/// from their own row types; the values mean the same on both platforms.
public struct LeoAgentSortKey: Equatable, Sendable {
    public let name: String
    public let displayName: String
    /// The snapshot's last-activity time (Mac `metadata.lastActiveAt`, iOS `lastActivityAt`).
    public let lastActivity: Date?
    /// Start of the agent's current busy streak; nil when it isn't active.
    public let activeSince: Date?
    public let status: LeoAgentSortStatus
    public let spawnedAt: Date?

    public init(
        name: String, displayName: String, lastActivity: Date? = nil, activeSince: Date? = nil,
        status: LeoAgentSortStatus = .runningOrIdle, spawnedAt: Date? = nil
    ) {
        self.name = name
        self.displayName = displayName
        self.lastActivity = lastActivity
        self.activeSince = activeSince
        self.status = status
        self.spawnedAt = spawnedAt
    }
}

/// The section orderings (spec 2026-12-02-section-sort). Pure and stable:
/// elements that compare equal keep their input order.
public enum LeoAgentOrdering {
    /// Agent names in `sort`'s order. Manual (and a mode this build doesn't
    /// know) keeps the input order.
    public static func ordered(_ keys: [LeoAgentSortKey], by sort: LeoSectionSort) -> [String] {
        ordered(keys, key: \.self, by: sort).map(\.name)
    }

    /// `elements` in `sort`'s order, read through `key`.
    public static func ordered<Element>(
        _ elements: [Element], key: (Element) -> LeoAgentSortKey, by sort: LeoSectionSort
    ) -> [Element] {
        switch sort.effective {
        case .manual, .unknown: elements
        case .name: sorted(elements, key: key) { nameAscending($0, $1) }
        case .activity: activityOrdered(elements, key: key)
        case .status: sorted(elements, key: key) { $0.status != $1.status ? $0.status < $1.status : nameAscending($0, $1) }
        case .created: sorted(elements, key: key) { earlierFirst($0.spawnedAt, $1.spawnedAt) ?? nameAscending($0, $1) }
        }
    }

    /// Recent Activity: active rows first, newest streak first (busy agents
    /// hold their places rather than leapfrogging as `lastActivity` ticks);
    /// then the rest, newest activity first; ties and rows without a time by
    /// display name. A caller that wants today's "no row has a time, keep the
    /// input order" rule checks that itself.
    public static func activityOrdered(_ keys: [LeoAgentSortKey]) -> [String] {
        activityOrdered(keys, key: \.self).map(\.name)
    }

    public static func activityOrdered<Element>(_ elements: [Element], key: (Element) -> LeoAgentSortKey) -> [Element] {
        sorted(elements, key: key) { lhs, rhs in
            activeFirst(lhs, rhs) ?? newerFirst(rankTime(lhs), rankTime(rhs)) ?? nameAscending(lhs, rhs)
        }
    }

    // MARK: Comparators

    private static func sorted<Element>(
        _ elements: [Element], key: (Element) -> LeoAgentSortKey, by areInOrder: (LeoAgentSortKey, LeoAgentSortKey) -> Bool
    ) -> [Element] {
        elements.enumerated()
            .map { (offset: $0.offset, element: $0.element, key: key($0.element)) }
            .sorted { lhs, rhs in
                if areInOrder(lhs.key, rhs.key) { return true }
                if areInOrder(rhs.key, lhs.key) { return false }
                return lhs.offset < rhs.offset
            }
            .map(\.element)
    }

    private static func rankTime(_ key: LeoAgentSortKey) -> Date? { key.activeSince ?? key.lastActivity }

    /// Nil when both rows are in the same tier.
    private static func activeFirst(_ lhs: LeoAgentSortKey, _ rhs: LeoAgentSortKey) -> Bool? {
        let lhsActive = lhs.activeSince != nil
        let rhsActive = rhs.activeSince != nil
        return lhsActive == rhsActive ? nil : lhsActive
    }

    private static func newerFirst(_ lhs: Date?, _ rhs: Date?) -> Bool? {
        switch (lhs, rhs) {
        case let (lhs?, rhs?): lhs == rhs ? nil : lhs > rhs
        case (.some, nil): true
        case (nil, .some): false
        case (nil, nil): nil
        }
    }

    private static func earlierFirst(_ lhs: Date?, _ rhs: Date?) -> Bool? {
        switch (lhs, rhs) {
        case let (lhs?, rhs?): lhs == rhs ? nil : lhs < rhs
        case (.some, nil): true
        case (nil, .some): false
        case (nil, nil): nil
        }
    }

    /// Display name, localized and case-insensitive, then the raw name.
    private static func nameAscending(_ lhs: LeoAgentSortKey, _ rhs: LeoAgentSortKey) -> Bool {
        let comparison = lhs.displayName.localizedCaseInsensitiveCompare(rhs.displayName)
        if comparison != .orderedSame { return comparison == .orderedAscending }
        return lhs.name < rhs.name
    }
}
