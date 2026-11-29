import Foundation
import Testing

@testable import LeoKit

/// B-475: the provider stream's redial delay resets only after a stream that
/// stayed up, not on every hello.
@MainActor
struct LeoClientToolsSessionBackoffTests {
    private let client = FakeClientTools()
    private let executor = FakeToolsExecutor()
    private let delays = LockedDelays()
    private let clock = TickClock()

    private func session() -> LeoClientToolsSession {
        let delays = delays
        return LeoClientToolsSession(
            host: .remote("dionysus"), client: client, executor: executor, isPlatformSupported: true,
            stableAfter: .nanoseconds(30), now: { [clock] in clock.now }, sleep: { delays.record($0) }
        )
    }

    /// Opens the next stream, says hello, lets `ticks` pass, drops it.
    private func cycle(streams expected: Int, upFor ticks: UInt64) async {
        await awaitCondition { client.streams.count == expected }
        client.send(.hello(clientID: "ct_\(expected)"))
        await awaitCondition { client.registered.count == expected }
        clock.advance(by: ticks)
        client.drop()
    }

    @Test func crashLoopingDaemonIsRedialedWithGrowingDelays() async {
        let session = session()
        defer { session.stop() }
        session.setAdvertised(true)
        session.start()
        for stream in 1...4 { await cycle(streams: stream, upFor: 0) }
        await awaitCondition { delays.values.count >= 4 }
        #expect(delays.values.prefix(4) == [.seconds(1), .seconds(2), .seconds(4), .seconds(8)])
    }

    @Test func streamThatStaysUpRestartsTheDelays() async {
        let session = session()
        defer { session.stop() }
        session.setAdvertised(true)
        session.start()
        await cycle(streams: 1, upFor: 0)
        await cycle(streams: 2, upFor: 0)
        await cycle(streams: 3, upFor: 60)
        await cycle(streams: 4, upFor: 0)
        await awaitCondition { delays.values.count >= 4 }
        #expect(delays.values.prefix(4) == [.seconds(1), .seconds(2), .seconds(1), .seconds(2)])
    }
}

private final class LockedDelays: @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [Duration] = []
    var values: [Duration] { lock.lock(); defer { lock.unlock() }; return recorded }
    func record(_ delay: Duration) { lock.lock(); recorded.append(delay); lock.unlock() }
}

private final class TickClock: @unchecked Sendable {
    private let lock = NSLock()
    private var nanoseconds: UInt64 = 1_000
    var now: UInt64 { lock.lock(); defer { lock.unlock() }; return nanoseconds }
    func advance(by ticks: UInt64) { lock.lock(); nanoseconds += ticks; lock.unlock() }
}
