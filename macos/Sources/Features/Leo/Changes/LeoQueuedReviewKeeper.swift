import Combine
import Foundation

/// The app-level owner of queued reviews. A review waiting for its machine is delivered when that
/// machine connects, whether or not a window is open, so every session that has one is kept alive
/// (and listening) here, and let go once nothing is queued and no window holds it. It restores the
/// queued reviews found on disk at launch; sessions made later (a window queues one while offline)
/// are watched as they are made.
///
/// A session is held as a window holds it (`attach`), so a window closing never ends it.
@MainActor final class LeoQueuedReviewKeeper {
    private struct Watch {
        weak var session: LeoReviewSession?
        let subscription: AnyCancellable
    }

    private let drafts: LeoReviewDraftStore
    private let sessions: LeoReviewSessions
    private let make: (_ hostKey: String, _ agent: String) -> LeoReviewSession?
    private var watches: [ObjectIdentifier: Watch] = [:]
    private var held: [ObjectIdentifier: LeoReviewSession] = [:]

    /// - Parameter make: a session for a machine and agent; nil when the machine is gone.
    init(
        drafts: LeoReviewDraftStore, sessions: LeoReviewSessions,
        make: @escaping (_ hostKey: String, _ agent: String) -> LeoReviewSession?
    ) {
        self.drafts = drafts
        self.sessions = sessions
        self.make = make
        sessions.didMake = { [weak self] in self?.watch($0) }
    }

    /// The sessions kept alive now.
    var heldCount: Int { held.count }

    /// Launch: a session for every review the last run left queued. Each sends when its machine
    /// connects (or at once, if it already is).
    func restore() {
        for key in drafts.queued() {
            _ = sessions.session(hostKey: key.host, agent: key.agent, making: { make(key.host, key.agent) })
        }
    }

    private func watch(_ session: LeoReviewSession) {
        watches = watches.filter { $0.value.session != nil }
        let id = ObjectIdentifier(session)
        watches[id] = Watch(
            session: session,
            subscription: session.hasPendingDelivery.sink { [weak self, weak session] pending in
                guard let session else { return }
                self?.update(session, isPending: pending)
            })
    }

    private func update(_ session: LeoReviewSession, isPending: Bool) {
        let id = ObjectIdentifier(session)
        if isPending {
            guard held[id] == nil, !session.isStopped else { return }
            session.attach()
            held[id] = session
        } else if let kept = held.removeValue(forKey: id) {
            kept.detach()
        }
    }
}
