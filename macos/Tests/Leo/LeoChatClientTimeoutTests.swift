import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The Mac's chat clients reach machines over a slow ssh tunnel, so they ask
/// for the tunnelled chat deadline themselves; LeoKit's default (shared with
/// iOS) is not what gives them 15 seconds.
struct LeoChatClientTimeoutTests {
    @Test func theMacsChatClientWaitsFifteenSecondsForAThreadList() async throws {
        let transport = ThreadsTimeoutTransport()

        _ = try await LeoChatPaneModel.makeClient(socketPath: "/tmp/leo.sock", transport: transport).threads()

        #expect(transport.timeouts == [LeoConnectionTimeouts.chat])
    }
}

private final class ThreadsTimeoutTransport: LeoDaemonTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [TimeInterval] = []
    var timeouts: [TimeInterval] { lock.withLock { recorded } }

    func send(_ request: LeoHTTPRequest, socketPath _: String, timeout: TimeInterval) async throws -> LeoHTTPResponse {
        lock.withLock { recorded.append(timeout) }
        return LeoHTTPResponse(status: 200, body: Data(#"{"ok":true,"data":[]}"#.utf8))
    }
}
