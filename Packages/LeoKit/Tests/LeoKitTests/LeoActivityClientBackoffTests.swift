import Foundation
import Testing

@testable import LeoKit

/// B-475: a daemon that says hello and drops again must not be redialed at
/// the initial rate forever.
struct LeoActivityClientBackoffTests {
    @Test func crashLoopingDaemonIsRedialedWithGrowingDelays() async throws {
        let delays = DelayLog()
        let transport = HelloThenDropTransport()
        let client = try LeoActivityClient(
            config: LeoObserveConfig(baseURL: #require(URL(string: "http://127.0.0.1:8370")), token: "token"),
            transport: transport, initialBackoff: 1, maximumBackoff: 8,
            sleep: { delay in await delays.record(delay) }
        )
        let consumer = Task { for await _ in await client.events() {} }
        await awaitCondition(message: "Client did not redial five times") { await delays.values.count >= 5 }
        consumer.cancel()
        #expect(await delays.values.prefix(5) == [1, 2, 4, 8, 8])
    }

    @Test func streamThatStaysUpLongEnoughRestartsTheBackoff() async throws {
        let delays = DelayLog()
        let clock = TestClock()
        // Two quick drops, then a connection that holds for 60 ticks (stable at 30), then a quick one.
        let transport = HelloThenDropTransport(clock: clock, uptimes: [0, 0, 60, 0])
        let client = try LeoActivityClient(
            config: LeoObserveConfig(baseURL: #require(URL(string: "http://127.0.0.1:8370")), token: "token"),
            transport: transport, initialBackoff: 1, maximumBackoff: 8, stableAfter: 30,
            now: { clock.now }, sleep: { delay in await delays.record(delay) }
        )
        let consumer = Task { for await _ in await client.events() {} }
        await awaitCondition(message: "Client did not redial four times") { await delays.values.count >= 4 }
        consumer.cancel()
        #expect(await delays.values.prefix(4) == [1, 2, 1, 2])
    }

    @Test func connectionThatNeverSaidHelloKeepsClimbing() {
        var backoff = LeoReconnectBackoff(initial: 1, maximum: 4, stableAfter: 30)
        #expect([0, 100, 200, 300].map { backoff.dropped(at: UInt64($0)) } == [1, 2, 4, 4])
    }
}

private actor DelayLog {
    private(set) var values: [UInt64] = []
    func record(_ delay: UInt64) { values.append(delay) }
}

/// Every connection says hello at once and then drops.
private struct HelloThenDropTransport: LeoActivityTransport {
    var clock: TestClock?
    /// Clock ticks each successive connection stays up after hello; 0 for the rest.
    var uptimes: [UInt64] = []
    private let connections = TestCounter()

    init(clock: TestClock? = nil, uptimes: [UInt64] = []) {
        self.clock = clock
        self.uptimes = uptimes
    }

    func fetch(_ request: URLRequest) async throws -> (Data, Int) { (Data(), 200) }

    func stream(_ request: URLRequest) -> AsyncThrowingStream<Data, Error> {
        let index = connections.next()
        return AsyncThrowingStream { continuation in
            continuation.yield(Data("event: hello\ndata: {\"seq\":1}\n\n".utf8))
            if index < uptimes.count { clock?.advanceAfterNextRead(by: uptimes[index]) }
            continuation.finish(throwing: LeoDaemonError.transport("stream failed"))
        }
    }
}

private final class TestCounter: @unchecked Sendable {
    private let lock = NSLock()
    private var value = 0
    func next() -> Int { lock.lock(); defer { lock.unlock() }; value += 1; return value - 1 }
}

/// A monotonic clock the test advances by hand (one tick per nanosecond). A
/// connection's uptime is scheduled to land right after the client reads the
/// clock for its hello, so the hello is stamped before the uptime passes.
private final class TestClock: @unchecked Sendable {
    private let lock = NSLock()
    private var nanoseconds: UInt64 = 1_000
    private var pending: UInt64 = 0

    var now: UInt64 {
        lock.lock(); defer { lock.unlock() }
        let value = nanoseconds
        nanoseconds += pending
        pending = 0
        return value
    }

    func advanceAfterNextRead(by ticks: UInt64) { lock.lock(); pending += ticks; lock.unlock() }
}
