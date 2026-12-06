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

    /// Told of every session made, so the app-level owner can keep one that has a review queued.
    var didMake: (@MainActor (LeoReviewSession) -> Void)?

    /// The agent's session, made by `make` when no window has one open.
    func session(hostKey: String, agent: String, make: () -> LeoReviewSession) -> LeoReviewSession {
        // `make` always produces one here, so the optional form never comes back nil.
        guard let session = session(hostKey: hostKey, agent: agent, making: { make() }) else { preconditionFailure("make returned a session") }
        return session
    }

    /// Like `session(hostKey:agent:make:)`, for a `make` that may have nothing to make (a machine
    /// that is no longer configured).
    func session(hostKey: String, agent: String, making make: () -> LeoReviewSession?) -> LeoReviewSession? {
        let key = Key(hostKey: hostKey, agent: agent)
        if let live = slots[key]?.session, !live.isStopped { return live }
        guard let made = make() else { return nil }
        let slot = slots[key] ?? Slot()
        slot.session = made
        slots[key] = slot
        didMake?(made)
        return made
    }
}
