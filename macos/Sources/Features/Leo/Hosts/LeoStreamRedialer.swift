import Foundation
import LeoKit
import OSLog

/// Keeps one remote machine's event stream alive across blips, over the
/// tunnel that is still up. When the stream ends it waits (0.5, 1, 2, 4,
/// then 8 s, starting over once a stream has stayed up 30 s), asks `/health`
/// whether the daemon still answers, and subscribes again. The consumer
/// never sees the drop: the stream it holds stays open until it stops
/// listening. Every `/health` answer goes to `onHealth`, where the registry
/// decides when a dead daemon justifies rebuilding the tunnel; the consumer
/// is told through `onRedialing` once a redial has failed twice, so the
/// machine's header can show "connecting" without the connection changing.
struct LeoStreamRedialer: Sendable {
    typealias Sleep = @Sendable (Duration) async throws -> Void

    static let initialDelay: UInt64 = 500_000_000
    static let maximumDelay: UInt64 = 8_000_000_000
    /// The redial (counting from one) at which the header starts showing "connecting".
    static let connectingAttempt = 3
    private static let logger = Logger(subsystem: "studio.blackpaw.leo.macos", category: "leo")

    let host: LeoHostID
    let subscribe: @Sendable () async -> AsyncStream<LeoObserveEvent>
    /// The answer, or nil when another probe of this connection is outstanding and reports it.
    let probeHealth: @Sendable () async -> Bool?
    let sleep: Sleep
    /// A monotonic clock in nanoseconds.
    let now: @Sendable () -> UInt64
    let onHealth: @Sendable (Bool) -> Void
    let onRedialing: @Sendable (Bool) -> Void

    func events() -> AsyncStream<LeoObserveEvent> {
        AsyncStream { continuation in
            let task = Task { await run(continuation) }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func run(_ continuation: AsyncStream<LeoObserveEvent>.Continuation) async {
        var backoff = LeoReconnectBackoff(initial: Self.initialDelay, maximum: Self.maximumDelay)
        var redials = 0
        var isShowingConnecting = false
        defer { if isShowingConnecting { onRedialing(false) } }
        while !Task.isCancelled {
            for await event in await subscribe() {
                if case .disconnected = event { break }
                if case .hello = event {
                    backoff.connected(at: now())
                    redials = 0
                    if isShowingConnecting {
                        isShowingConnecting = false
                        onRedialing(false)
                    }
                }
                continuation.yield(event)
            }
            while !Task.isCancelled {
                redials += 1
                let delay = backoff.dropped(at: now())
                if redials >= Self.connectingAttempt, !isShowingConnecting {
                    isShowingConnecting = true
                    onRedialing(true)
                }
                Self.logger.log("redial host=\(host.displayName, privacy: .public) attempt=\(redials) delay_ms=\(delay / 1_000_000)")
                do { try await sleep(.nanoseconds(Int64(delay))) } catch { return }
                guard let isHealthy = await probeHealth() else { continue }
                onHealth(isHealthy)
                if isHealthy { break }
            }
        }
    }
}
