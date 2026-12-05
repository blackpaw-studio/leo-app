import Foundation

/// Exponential delays between stream reconnects. A connection earns a reset
/// only by staying up `stableAfter` nanoseconds after its hello; a daemon that
/// says hello and drops again (a crash loop) keeps climbing to `maximum`
/// instead of being redialed at the initial rate forever (B-475).
public struct LeoReconnectBackoff: Sendable {
    /// How long a stream must stay up before the next drop starts over.
    public static let defaultStableAfter: UInt64 = 30_000_000_000
    /// `defaultStableAfter` as a `Duration`.
    public static let defaultStableWindow: Duration = .nanoseconds(Int64(defaultStableAfter))

    private let initial: UInt64
    private let maximum: UInt64
    private let stableAfter: UInt64
    private var upcoming: UInt64
    private var helloAt: UInt64?

    public init(initial: UInt64, maximum: UInt64, stableAfter: UInt64 = Self.defaultStableAfter) {
        self.initial = initial
        self.maximum = maximum
        self.stableAfter = stableAfter
        upcoming = initial
    }

    /// The open stream said hello at `now` (nanoseconds on a monotonic clock).
    public mutating func connected(at now: UInt64) {
        helloAt = helloAt ?? now
    }

    /// The stream dropped at `now`; returns how long to wait before redialing.
    public mutating func dropped(at now: UInt64) -> UInt64 {
        if let helloAt, now >= helloAt, now - helloAt >= stableAfter { upcoming = initial }
        helloAt = nil
        let delay = min(upcoming, maximum)
        upcoming = upcoming > maximum / 2 ? maximum : upcoming * 2
        return delay
    }
}
