import Foundation

/// The live review sessions of the app, one per (machine, agent), so every window on an agent finds
/// the same one. A session is held weakly: it lives while a window's model uses it, and the next
/// window after the last closed starts from what is on disk.
@MainActor final class LeoReviewSessions {
    private struct Key: Hashable {
        var hostKey: String
        var agent: String
    }

    private final class Slot { weak var session: LeoReviewSession? }

    private var slots: [Key: Slot] = [:]

    /// The agent's session, made by `make` when no window has one open.
    func session(hostKey: String, agent: String, make: () -> LeoReviewSession) -> LeoReviewSession {
        let key = Key(hostKey: hostKey, agent: agent)
        if let live = slots[key]?.session, !live.isStopped { return live }
        let made = make()
        let slot = slots[key] ?? Slot()
        slot.session = made
        slots[key] = slot
        return made
    }
}
