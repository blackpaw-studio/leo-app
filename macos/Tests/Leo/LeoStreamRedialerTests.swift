import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A stream blip over a live tunnel is redialed quietly: the consumer never
/// sees the drop, and the header only shows "connecting" once the redial has
/// failed twice.
@Suite(.timeLimit(.minutes(1)))
struct LeoStreamRedialerTests {
    private static let hello = LeoObserveEvent.hello(seq: 1, at: nil, version: "1", serverTime: nil, bootID: "boot", features: [])

    @Test func redialWithinTwoAttemptsShowsNoStateChange() async throws {
        let rig = Rig(probes: [true, true])
        let stream = rig.redialer.events()
        var received: [LeoObserveEvent] = []
        let consumer = Task { for await event in stream { received.append(event); rig.signalReceived() } }
        defer { consumer.cancel() }
        try await until { rig.streams.subscribeCount == 1 }

        // Drop 1: hello, then the stream ends with a disconnect.
        rig.streams.yield(0, Self.hello)
        rig.streams.yield(0, .disconnected(reason: "Connection closed"))
        rig.streams.finish(0)
        try await until { rig.sleeper.pendingCount == 1 }
        rig.sleeper.fireAll()
        // Redial 1 connects but ends again without a hello: redial 2.
        try await until { rig.streams.subscribeCount == 2 }
        rig.streams.finish(1)
        try await until { rig.sleeper.pendingCount == 1 }
        rig.sleeper.fireAll()
        try await until { rig.streams.subscribeCount == 3 }
        rig.streams.yield(2, Self.hello)
        try await until { rig.health.values.count == 2 && rig.receivedCount == 2 }

        #expect(rig.sleeper.requested == [.milliseconds(500), .seconds(1)])
        #expect(received == [Self.hello, Self.hello], "the drop itself never reaches the feed")
        #expect(rig.redialing.values.isEmpty, "two quiet attempts leave the header alone")
        #expect(rig.health.values == [true, true])
    }

    @Test func thirdAttemptShowsConnecting() async throws {
        let rig = Rig(probes: [false, false, false, true])
        let stream = rig.redialer.events()
        let consumer = Task { for await _ in stream { rig.signalReceived() } }
        defer { consumer.cancel() }
        try await until { rig.streams.subscribeCount == 1 }

        rig.streams.yield(0, Self.hello)
        rig.streams.finish(0)
        for attempt in 1...3 {
            try await until { rig.sleeper.requested.count == attempt && rig.sleeper.pendingCount == 1 }
            #expect(rig.redialing.values == (attempt == 3 ? [true] : []), "attempt \(attempt)")
            rig.sleeper.fireAll()
            try await until { rig.health.values.count == attempt }
        }
        try await until { rig.sleeper.requested.count == 4 && rig.sleeper.pendingCount == 1 }
        rig.sleeper.fireAll()
        try await until { rig.streams.subscribeCount == 2 }
        rig.streams.yield(1, Self.hello)
        try await until { rig.redialing.values == [true, false] }

        #expect(rig.sleeper.requested == [.milliseconds(500), .seconds(1), .seconds(2), .seconds(4)])
        #expect(rig.health.values == [false, false, false, true])
    }

    /// A probe skipped because a recovery trigger's is outstanding reports
    /// nothing (that one does), and the redial tries again on its backoff.
    @Test func aSkippedProbeCountsNothingAndTheRedialTriesAgain() async throws {
        let rig = Rig(probes: [nil, true])
        let stream = rig.redialer.events()
        let consumer = Task { for await _ in stream { rig.signalReceived() } }
        defer { consumer.cancel() }
        try await until { rig.streams.subscribeCount == 1 }

        rig.streams.yield(0, Self.hello)
        rig.streams.finish(0)
        try await until { rig.sleeper.requested.count == 1 && rig.sleeper.pendingCount == 1 }
        rig.sleeper.fireAll()
        try await until { rig.sleeper.requested.count == 2 && rig.sleeper.pendingCount == 1 }
        #expect(rig.health.values.isEmpty, "a skipped probe was recorded as an answer")
        #expect(rig.streams.subscribeCount == 1, "the redial resubscribed without a healthy answer")
        rig.sleeper.fireAll()
        try await until { rig.streams.subscribeCount == 2 }

        #expect(rig.sleeper.requested == [.milliseconds(500), .seconds(1)])
        #expect(rig.health.values == [true])
    }

    @Test func stoppingTheConsumerStopsTheRedials() async throws {
        let rig = Rig(probes: [true])
        let stream = rig.redialer.events()
        let consumer = Task { for await _ in stream {} }
        try await until { rig.streams.subscribeCount == 1 }
        rig.streams.finish(0)
        try await until { rig.sleeper.pendingCount == 1 }

        consumer.cancel()
        try await until { rig.sleeper.pendingCount == 0 }

        #expect(rig.streams.subscribeCount == 1)
        #expect(rig.health.values.isEmpty)
    }

    @Test func aStreamThatStaysUpThirtySecondsRedialsFromTheStartAgain() async throws {
        let rig = Rig(probes: [true, true, true])
        let stream = rig.redialer.events()
        let consumer = Task { for await _ in stream { rig.signalReceived() } }
        defer { consumer.cancel() }
        try await until { rig.streams.subscribeCount == 1 }

        rig.streams.yield(0, Self.hello)
        rig.streams.finish(0)
        try await until { rig.sleeper.requested.count == 1 && rig.sleeper.pendingCount == 1 }
        rig.sleeper.fireAll()
        try await until { rig.streams.subscribeCount == 2 }
        rig.streams.yield(1, Self.hello)
        try await until { rig.receivedCount == 2 }
        rig.clock.advance(seconds: 31)
        rig.streams.finish(1)
        try await until { rig.sleeper.requested.count == 2 && rig.sleeper.pendingCount == 1 }

        #expect(rig.sleeper.requested == [.milliseconds(500), .milliseconds(500)])
    }
}

/// The redialer's injected world: scripted streams, a manual sleeper and clock.
private final class Rig: @unchecked Sendable {
    let streams = ScriptedStreams()
    let sleeper = LeoManualSleeper()
    let clock = LeoManualUptime()
    let health = LeoLockedLog<Bool>()
    let redialing = LeoLockedLog<Bool>()
    private let probes: LeoLockedLog<Bool?>
    private let probeIndex = ManualCounter()
    private let received = ManualCounter()

    /// `nil` is a probe skipped because another one of the connection was outstanding.
    init(probes script: [Bool?]) {
        probes = LeoLockedLog<Bool?>()
        script.forEach(probes.append)
    }

    var receivedCount: Int { received.value }
    func signalReceived() { received.increment() }

    var redialer: LeoStreamRedialer {
        LeoStreamRedialer(
            host: .remote("a"),
            subscribe: { [streams] in streams.next() },
            probeHealth: { [probes, probeIndex] in
                let index = probeIndex.increment() - 1
                return probes.values.indices.contains(index) ? probes.values[index] : .some(true)
            },
            sleep: { [sleeper] in try await sleeper.sleep($0) },
            now: { [clock] in clock.now },
            onHealth: { [health] in health.append($0) },
            onRedialing: { [redialing] in redialing.append($0) }
        )
    }
}

private final class ManualCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var count = 0
    var value: Int { lock.withLock { count } }
    @discardableResult func increment() -> Int { lock.withLock { count += 1; return count } }
}
