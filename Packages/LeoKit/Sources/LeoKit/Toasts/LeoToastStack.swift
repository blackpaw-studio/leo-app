import Foundation

/// What a toast opens when clicked.
public enum LeoToastTarget: Hashable, Sendable {
    case agent(LeoAgentID)
    case chat(LeoAgentID)
}

public struct LeoToast: Identifiable, Equatable, Sendable {
    public enum Kind: Equatable, Sendable {
        case needsInput, finished, errored, chat
    }

    public let id: UUID
    public let target: LeoToastTarget
    public let kind: Kind
    /// "agent · host".
    public let title: String
    /// One line of plain text.
    public let line: String
    /// Wall clock, for the relative time shown on the card.
    public let postedAt: Date

    public init(
        id: UUID = UUID(), target: LeoToastTarget, kind: Kind, title: String, line: String, postedAt: Date
    ) {
        self.id = id
        self.target = target
        self.kind = kind
        self.title = title
        self.line = line
        self.postedAt = postedAt
    }

    /// Needs-input toasts wait for the user; the rest time out.
    var autoDismisses: Bool { kind != .needsInput }
}

/// The toasts on screen. Pure: callers pass a monotonic `now`.
public struct LeoToastStack: Sendable, Equatable {
    public static let autoDismiss: TimeInterval = 6
    public static let maxVisible = 3

    private struct Entry: Equatable, Sendable {
        let toast: LeoToast
        /// When the toast expires; nil for a persistent or hovered toast.
        var deadline: TimeInterval?
        /// Time left, held while hovered.
        var remaining: TimeInterval?
    }

    /// Oldest first.
    private var entries: [Entry] = []

    public init() {}

    /// Newest first, at most `maxVisible`.
    public var visible: [LeoToast] {
        entries.suffix(Self.maxVisible).reversed().map(\.toast)
    }

    public var overflowCount: Int { max(entries.count - Self.maxVisible, 0) }

    public var nextDeadline: TimeInterval? { entries.compactMap(\.deadline).min() }

    /// A toast for the same target replaces the older one.
    public mutating func push(_ toast: LeoToast, now: TimeInterval) {
        entries.removeAll { $0.toast.target == toast.target }
        entries.append(Entry(toast: toast, deadline: toast.autoDismisses ? now + Self.autoDismiss : nil, remaining: nil))
    }

    public mutating func dismiss(id: LeoToast.ID) {
        entries.removeAll { $0.toast.id == id }
    }

    public mutating func dismiss(target: LeoToastTarget) {
        entries.removeAll { $0.toast.target == target }
    }

    /// Removes `target`'s toast only if it is of `kind`: a needs-input toast
    /// that no longer applies, not the finished one that replaced it.
    public mutating func dismiss(target: LeoToastTarget, kind: LeoToast.Kind) {
        entries.removeAll { $0.toast.target == target && $0.toast.kind == kind }
    }

    /// After a baseline for `host`: removes its needs-input toasts for agents
    /// not in `waiting`, whose prompt was answered while the feed was down.
    public mutating func dismissNeedsInput(on host: LeoHostID, exceptWaiting waiting: Set<String>) {
        entries.removeAll { entry in
            guard entry.toast.kind == .needsInput, case .agent(let id) = entry.toast.target else { return false }
            return id.host == host && !waiting.contains(id.name)
        }
    }

    /// After a list of `host`'s agents: removes every toast (agent or chat)
    /// of an agent not in `listed`. A deleted or pruned agent gets no
    /// attention transition, so nothing else would clear its toasts.
    public mutating func dismissAgents(on host: LeoHostID, exceptListed listed: Set<String>) {
        entries.removeAll { entry in
            let id: LeoAgentID
            switch entry.toast.target {
            case .agent(let agent), .chat(let agent): id = agent
            }
            return id.host == host && !listed.contains(id.name)
        }
    }

    public mutating func setHovering(id: LeoToast.ID, _ isHovering: Bool, now: TimeInterval) {
        guard let index = entries.firstIndex(where: { $0.toast.id == id }), entries[index].toast.autoDismisses else { return }
        if isHovering, let deadline = entries[index].deadline {
            entries[index].remaining = max(deadline - now, 0)
            entries[index].deadline = nil
        } else if !isHovering, let remaining = entries[index].remaining {
            entries[index].deadline = now + remaining
            entries[index].remaining = nil
        }
    }

    /// Removes and returns the toasts whose timers ran out.
    @discardableResult
    public mutating func tick(now: TimeInterval) -> [LeoToast.ID] {
        let expired = entries.filter { $0.deadline.map { $0 <= now } ?? false }.map(\.toast.id)
        entries.removeAll { expired.contains($0.toast.id) }
        return expired
    }
}
