import Foundation
import Testing

@testable import LeoKit

struct LeoWebDaemonControlTests {
    @Test func webMessagePostsTextToV1Route() async throws {
        let transport = FakeWebTransport(responses: [200: #"{"ok":true,"data":{"transport":"tmux"}}"#])
        let delivery = try await LeoWebDaemonClient(transport: transport).message("a b", text: "hi")

        #expect(delivery == .delivered(transport: "tmux"))
        let request = try #require(await transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.path == "/api/v1/agents/a%20b/message")
        #expect(try Self.object(request)["text"] as? String == "hi")
    }

    @Test(arguments: [
        (202, #"{"ok":true}"#),
        (200, #"{"ok":true,"data":{"queued":true}}"#),
    ])
    func webMessageQueuedWhenAcceptedLater(status: Int, body: String) async throws {
        let transport = FakeWebTransport(responses: [status: body])
        let delivery = try await LeoWebDaemonClient(transport: transport).message("a", text: "hi")
        #expect(delivery == .queued)
    }

    @Test func webCompactAndClearPostToV1Routes() async throws {
        let transport = FakeWebTransport(responses: [200: #"{"ok":true}"#])
        let client = LeoWebDaemonClient(transport: transport)
        try await client.compact("a/b", instructions: nil)
        try await client.compact("a", instructions: "keep the plan")
        try await client.clear("a b")

        let requests = await transport.requests
        #expect(requests.map(\.method) == ["POST", "POST", "POST"])
        #expect(requests.map(\.path) == [
            "/api/v1/agents/a%2Fb/compact", "/api/v1/agents/a/compact", "/api/v1/agents/a%20b/clear",
        ])
        #expect(requests[0].body == nil)
        #expect(try Self.object(requests[1])["instructions"] as? String == "keep the plan")
        #expect(requests[2].body == nil)
    }

    @Test(arguments: [
        (401, "unauthorized", true),
        (403, "forbidden", true),
        (404, "not_found", false),
        (413, "too_large", false),
    ])
    func webControlStatusMapsToCodes(status: Int, code: String, isDenial: Bool) async {
        let transport = FakeWebTransport(responses: [status: ""])
        let client = LeoWebDaemonClient(transport: transport)
        await #expect(throws: LeoDaemonError.daemon(code: code, message: "HTTP \(status)", matches: [])) {
            _ = try await client.message("a", text: "hi")
        }
        let error = LeoDaemonError.daemon(code: code, message: "", matches: [])
        #expect(error.isControlDenial == isDenial)
    }

    @Test func controlDenialIgnoresOtherErrors() {
        #expect(!LeoDaemonError.decoding("x").isControlDenial)
        #expect(!LeoDaemonError.hostUnavailable("x").isControlDenial)
    }

    @Test func socketAndWebShareTheControlWire() throws {
        let socket = try LeoControlWire.socket.request(.message, name: "a b", body: Data("x".utf8))
        let web = try LeoControlWire.web.request(.message, name: "a b", body: Data("x".utf8))
        #expect(socket.path == "/agents/a%20b/message")
        #expect(web.path == "/api/v1/agents/a%20b/message")
        #expect(socket.method == "POST" && web.method == "POST")
    }

    private static func object(_ request: LeoHTTPRequest) throws -> [String: Any] {
        let body = try #require(request.body)
        return try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
    }
}
