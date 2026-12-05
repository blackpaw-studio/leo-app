import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A tunnel's `/health` probe tolerates a slow link: 5 s, not 1 s.
struct LeoHealthProbeTimeoutTests {
    @Test func tunnelHealthProbeWaitsFiveSeconds() async throws {
        let transport = TimeoutRecordingTransport()
        let environment = LeoMachineRegistryTestSupport.environment(
            defaults: LeoInMemoryDefaults(), tunnels: LeoFakeTunnels(), transport: transport
        )

        let healthy = try await environment.makeHealthProbe()("/tmp/leo-test.sock")

        #expect(healthy)
        #expect(transport.timeouts == [5])
    }
}

private final class TimeoutRecordingTransport: LeoDaemonTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var recorded: [TimeInterval] = []
    var timeouts: [TimeInterval] { lock.withLock { recorded } }

    func send(_: LeoHTTPRequest, socketPath _: String, timeout: TimeInterval) async throws -> LeoHTTPResponse {
        lock.withLock { recorded.append(timeout) }
        return LeoHTTPResponse(status: 200, body: Data())
    }
}
