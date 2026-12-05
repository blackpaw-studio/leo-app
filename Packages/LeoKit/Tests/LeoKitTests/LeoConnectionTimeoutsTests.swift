import Foundation
import Testing

@testable import LeoKit

/// A slow tunnelled link must not read as an outage: list, `/state` and
/// chat requests wait 15 s before giving up.
struct LeoConnectionTimeoutsTests {
    private static let tolerantSeconds: TimeInterval = 15

    @Test func daemonListWaitsFifteenSeconds() async throws {
        let transport = TimeoutRecordingTransport()
        _ = try await LeoSocketDaemonClient(socketPath: "/tmp/leo.sock", transport: transport).listAgents()
        #expect(transport.timeouts == [Self.tolerantSeconds])
    }

    @Test func stateFetchWaitsFifteenSeconds() async throws {
        let transport = TimeoutRecordingTransport()
        _ = try await LeoSocketActivityClient(socketPath: "/tmp/leo.sock", transport: transport).fetchState()
        #expect(transport.timeouts == [Self.tolerantSeconds])
    }

    @Test func chatRequestGivenTheTunnelledDeadlineWaitsFifteenSeconds() async throws {
        let transport = TimeoutRecordingTransport()
        _ = try await LeoChatHTTPClient(transport: transport, defaultTimeout: LeoConnectionTimeouts.chat).threads()
        #expect(transport.timeouts == [Self.tolerantSeconds])
    }

    /// iOS builds this client with its defaults, and the longer deadline is
    /// for the Mac's tunnelled machines: the default stays where it was.
    @Test func chatClientDefaultStaysTenSeconds() async throws {
        let transport = TimeoutRecordingTransport()
        _ = try await LeoChatHTTPClient(transport: transport).threads()
        #expect(transport.timeouts == [10])
    }

    @Test func chatMutationAndTransferTimeoutsAreUnchanged() {
        let client = LeoChatHTTPClient(transport: TimeoutRecordingTransport())
        #expect(client.mutationTimeout == 30)
        #expect(client.transferTimeout == 300)
    }
}

private final class TimeoutRecordingTransport: LeoSocketActivityTransport, LeoChatTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [TimeInterval] = []
    var timeouts: [TimeInterval] { lock.withLock { recorded } }

    func send(_ request: LeoHTTPRequest, socketPath _: String, timeout: TimeInterval) async throws -> LeoHTTPResponse {
        respond(timeout, body: request.path == "/agents/list" ? #"{"ok":true,"data":[]}"# : nil)
    }
    func send(_: LeoHTTPRequest, timeout: TimeInterval) async throws -> LeoHTTPResponse { respond(timeout) }
    func stream(path _: String, socketPath _: String, idleTimeout _: TimeInterval) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { $0.finish() }
    }

    private func respond(_ timeout: TimeInterval, body: String? = nil) -> LeoHTTPResponse {
        lock.withLock { recorded.append(timeout) }
        return .init(status: 200, body: Data((body ?? #"{"ok":true,"data":{"agents":[],"threads":[]}}"#).utf8))
    }
}
