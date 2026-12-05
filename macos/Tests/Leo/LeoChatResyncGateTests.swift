import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A redialed stream says hello again; Leo Chat reloads its threads only
/// when the hello shows that something may have been missed.
struct LeoChatResyncGateTests {
    private static func hello(_ seq: Int, boot: String? = "boot-a") -> LeoObserveEvent {
        .hello(seq: seq, at: nil, version: "1", serverTime: nil, bootID: boot, features: [])
    }

    private static func tick(_ seq: Int) -> LeoObserveEvent { .briefConfigChanged(seq: seq, enabled: true) }

    @Test func theFirstHelloOfAConnectionResyncs() {
        var gate = LeoChatResyncGate()
        #expect(gate.signal(for: Self.hello(5)) == .resync)
    }

    @Test func sameBootNoGapRedialSkipsResync() {
        var gate = LeoChatResyncGate()
        _ = gate.signal(for: Self.hello(5))
        _ = gate.signal(for: Self.tick(6))
        _ = gate.signal(for: Self.tick(7))

        #expect(gate.signal(for: Self.hello(7)) == nil)
        #expect(gate.signal(for: Self.hello(7)) == nil, "and again after a second blip")
    }

    @Test func gapRedialResyncsOnce() {
        var gate = LeoChatResyncGate()
        _ = gate.signal(for: Self.hello(5))
        _ = gate.signal(for: Self.tick(7))

        #expect(gate.signal(for: Self.hello(9)) == .resync, "events 8 and 9 were missed")
        #expect(gate.signal(for: Self.hello(9)) == nil)
    }

    @Test func bootChangeResyncsOnce() {
        var gate = LeoChatResyncGate()
        _ = gate.signal(for: Self.hello(7, boot: "boot-a"))

        #expect(gate.signal(for: Self.hello(7, boot: "boot-b")) == .resync, "a restarted daemon may reuse sequence numbers")
        #expect(gate.signal(for: Self.hello(7, boot: "boot-b")) == nil)
    }

    @Test func aDaemonWithoutABootIdAlwaysResyncs() {
        var gate = LeoChatResyncGate()
        _ = gate.signal(for: Self.hello(7, boot: nil))

        #expect(gate.signal(for: Self.hello(7, boot: nil)) == .resync)
    }

    @Test func aGapOrSnapshotAlwaysResyncs() {
        var gate = LeoChatResyncGate()
        _ = gate.signal(for: Self.hello(5))

        #expect(gate.signal(for: .gap(expected: 6, received: 9)) == .resync)
        #expect(gate.signal(for: .snapshot([])) == .resync)
    }

    @Test func chatEventsPassThroughAndAdvanceTheSequence() {
        var gate = LeoChatResyncGate()
        _ = gate.signal(for: Self.hello(5))
        let seen = LeoObserveEvent.agentSeen(seq: 6, agent: "alpha", seenAt: Date(timeIntervalSince1970: 0))

        #expect(gate.signal(for: seen) == .agentSeen(agent: "alpha", seenAt: Date(timeIntervalSince1970: 0)))
        #expect(gate.signal(for: Self.hello(6)) == nil)
    }
}
