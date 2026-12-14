import Foundation
import Testing

@testable import LeoKit

@Suite("LeoPresenceHeartbeat")
struct LeoPresenceHeartbeatTests {
    private let local = LeoHostID.local
    private let remote = LeoHostID.remote("hestia")

    @Test("gaining presence PUTs every connected host")
    func gainingPresencePutsAll() {
        var beat = LeoPresenceHeartbeat()
        let commands = beat.step(now: 0, isPresent: true, connected: [local, remote])
        #expect(Set(commands) == [.put(local), .put(remote)])
        #expect(commands.count == 2)
    }

    @Test("no resend at 59 s, resend at 60 s")
    func resendsOnInterval() {
        var beat = LeoPresenceHeartbeat()
        _ = beat.step(now: 0, isPresent: true, connected: [local])
        #expect(beat.step(now: 59, isPresent: true, connected: [local]).isEmpty)
        #expect(beat.step(now: 60, isPresent: true, connected: [local]) == [.put(local)])
        #expect(beat.step(now: 119, isPresent: true, connected: [local]).isEmpty)
    }

    @Test("a host that connects while present gets an immediate PUT")
    func newHostPutsImmediately() {
        var beat = LeoPresenceHeartbeat()
        _ = beat.step(now: 0, isPresent: true, connected: [local])
        #expect(beat.step(now: 10, isPresent: true, connected: [local, remote]) == [.put(remote)])
    }

    @Test("losing presence DELETEs every host that was PUT, then goes quiet")
    func losingPresenceDeletes() {
        var beat = LeoPresenceHeartbeat()
        _ = beat.step(now: 0, isPresent: true, connected: [local, remote])
        let commands = beat.step(now: 30, isPresent: false, connected: [local, remote])
        #expect(Set(commands) == [.delete(local), .delete(remote)])
        #expect(beat.step(now: 31, isPresent: false, connected: [local, remote]).isEmpty)
        #expect(beat.nextDeadline == nil)
    }

    @Test("never DELETEs a host that was never PUT")
    func noDeleteWithoutPut() {
        var beat = LeoPresenceHeartbeat()
        #expect(beat.step(now: 0, isPresent: false, connected: [local]).isEmpty)
    }

    @Test("a host that disconnects is forgotten without a DELETE and gets a PUT on reconnect")
    func reconnectPuts() {
        var beat = LeoPresenceHeartbeat()
        _ = beat.step(now: 0, isPresent: true, connected: [local, remote])
        #expect(beat.step(now: 5, isPresent: true, connected: [local]).isEmpty)
        #expect(beat.step(now: 8, isPresent: true, connected: [local, remote]) == [.put(remote)])
    }

    @Test("a disconnected host is not DELETEd when presence is lost")
    func noDeleteToDisconnected() {
        var beat = LeoPresenceHeartbeat()
        _ = beat.step(now: 0, isPresent: true, connected: [local, remote])
        #expect(beat.step(now: 5, isPresent: false, connected: [local]) == [.delete(local)])
    }

    @Test("nextDeadline is the earliest-due host")
    func nextDeadlineIsEarliest() {
        var beat = LeoPresenceHeartbeat()
        #expect(beat.nextDeadline == nil)
        _ = beat.step(now: 0, isPresent: true, connected: [local])
        _ = beat.step(now: 20, isPresent: true, connected: [local, remote])
        #expect(beat.nextDeadline == 60)
        _ = beat.step(now: 60, isPresent: true, connected: [local, remote])
        #expect(beat.nextDeadline == 80)
    }

    @Test("not present means no commands")
    func notPresentIsQuiet() {
        var beat = LeoPresenceHeartbeat()
        #expect(beat.step(now: 0, isPresent: false, connected: [local, remote]).isEmpty)
    }
}
