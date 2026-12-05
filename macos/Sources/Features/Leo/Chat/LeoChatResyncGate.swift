import Foundation
import LeoKit

/// Decides which event-stream signals make Leo Chat reload its threads.
/// A hello follows every subscribe, including a quiet redial over the same
/// tunnel; reloading every thread then costs ~100 KB for nothing. The gate
/// remembers the daemon's boot id and the last event sequence, and lets a
/// hello through only when something may have been missed: a different
/// boot, an unseen sequence, or no history at all (a new connection).
struct LeoChatResyncGate: Equatable, Sendable {
    private var bootID: String?
    private var lastSequence: Int?

    /// The chat signal `event` should send, or nil to hold it back.
    mutating func signal(for event: LeoObserveEvent) -> LeoChatFeedSignal? {
        let signal = LeoChatFeedSignal(event)
        if case .hello(let sequence, _, _, _, let boot, _) = event {
            let isUnchanged = boot != nil && boot == bootID && sequence == lastSequence
            bootID = boot
            lastSequence = sequence
            return isUnchanged ? nil : signal
        }
        if event.sequence >= 0 { lastSequence = event.sequence }
        return signal
    }
}
