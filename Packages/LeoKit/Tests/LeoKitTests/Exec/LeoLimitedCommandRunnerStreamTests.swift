import Foundation
import Testing

@testable import LeoKit

/// The limiter permit behind a streamed command is held until the stream ends, and comes back
/// on every way it can end. A leaked permit shows up as a hang, so each test has a time limit.
@Suite(.timeLimit(.minutes(1)))
struct LeoLimitedCommandRunnerStreamTests {
    static let command = LeoCommand(argv: ["rg", "x"], directory: "/w", timeout: .seconds(30), outputLimit: 1 << 20)

    @Test func holdsThePermitUntilTheLastEvent() async throws {
        let gate = LeoTestGate()
        let inner = LeoScriptedStreamRunner { _ in [.text("a"), .wait(gate), .text("b"), .exit(0)] }
        let limiter = LeoCommandLimiter(permits: 1)
        var iterator = LeoLimitedCommandRunner(wrapping: inner, limiter: limiter).stream(Self.command).makeAsyncIterator()
        #expect(try await iterator.next() == .stdout(Data("a".utf8)))

        let next = Task {
            try await limiter.acquire()
            await limiter.release()
        }
        await limiter.waitUntilQueued(1)  // the stream still holds the only permit
        await gate.open()
        #expect(try await iterator.next() == .stdout(Data("b".utf8)))
        #expect(try await iterator.next() == .exit(status: 0, stderr: ""))
        #expect(try await iterator.next() == nil)
        try await next.value
    }

    @Test func returnsThePermitWhenTheCommandFails() async throws {
        let inner = LeoScriptedStreamRunner { _ in [.fail(.disconnected)] }
        let limiter = LeoCommandLimiter(permits: 1)
        await #expect(throws: LeoCommandError.disconnected) {
            for try await _ in LeoLimitedCommandRunner(wrapping: inner, limiter: limiter).stream(Self.command) {}
        }
        try await limiter.acquire()
    }

    @Test func returnsThePermitAndStopsTheCommandWhenTheConsumerLetsGo() async throws {
        let inner = LeoScriptedStreamRunner { _ in [.text("a"), .hang] }
        let limiter = LeoCommandLimiter(permits: 1)
        let runner = LeoLimitedCommandRunner(wrapping: inner, limiter: limiter)
        #expect(try await Self.firstEvent(of: runner.stream(Self.command)) == .stdout(Data("a".utf8)))
        try await limiter.acquire()
        #expect(inner.wasCancelled { _ in true })
    }

    @Test func returnsThePermitAndStopsTheCommandWhenTheConsumerIsCancelled() async throws {
        let inner = LeoScriptedStreamRunner { _ in [.text("a"), .hang] }
        let limiter = LeoCommandLimiter(permits: 1)
        let runner = LeoLimitedCommandRunner(wrapping: inner, limiter: limiter)
        let started = LeoTestGate()
        let consumer = Task {
            do {
                for try await _ in runner.stream(Self.command) { await started.open() }
            } catch {
                await started.open()  // never leave the test waiting on the gate
                throw error
            }
        }
        await started.wait()
        consumer.cancel()
        try await consumer.value
        try await limiter.acquire()
        #expect(inner.wasCancelled { _ in true })
    }

    @Test func aRunnerThatCannotStreamYieldsItsBufferedOutputOnce() async throws {
        let buffered = LeoFakeCommandRunner { _ in .ok("all of it", status: 1, stderr: "warn") }
        var events: [LeoCommandOutput] = []
        for try await event in buffered.outputStream(Self.command) { events.append(event) }
        #expect(events == [.stdout(Data("all of it".utf8)), .exit(status: 1, stderr: "warn")])
    }

    /// Reads one event and lets go of the stream.
    private static func firstEvent(of stream: LeoCommandStream) async throws -> LeoCommandOutput? {
        var iterator = stream.makeAsyncIterator()
        return try await iterator.next()
    }
}
