import Foundation
import Testing

@testable import LeoKit

/// Sends a request over a unix socket with `curl`, so the real config client can
/// talk to a scratch daemon from a test.
private struct CurlSocketTransport: LeoDaemonTransport {
    func send(_ request: LeoHTTPRequest, socketPath: String, timeout: TimeInterval) async throws -> LeoHTTPResponse {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/curl")
        var arguments = ["-s", "-m", "\(Int(timeout))", "--unix-socket", socketPath, "-X", request.method, "-w", "\n%{http_code}", "http://leo\(request.path)"]
        arguments += ["-H", "Content-Type: \(request.contentType ?? "application/json")"]
        for (name, value) in request.headers { arguments += ["-H", "\(name): \(value)"] }
        if request.body != nil { arguments += ["--data-binary", "@-"] }
        process.arguments = arguments
        let (input, output) = (Pipe(), Pipe())
        process.standardInput = input
        process.standardOutput = output
        try process.run()
        if let body = request.body { input.fileHandleForWriting.write(body) }
        try? input.fileHandleForWriting.close()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        guard let split = data.lastIndex(of: 10), let status = Int(String(decoding: data[data.index(after: split)...], as: UTF8.self)) else {
            throw LeoDaemonError.transport("curl produced no status")
        }
        return LeoHTTPResponse(status: status, body: data[..<split])
    }
}

/// Drives the executor against a scratch daemon, the way the app will. Set
/// `LEO_SETUP_E2E_SOCKET` to the socket of an isolated daemon (never the real
/// one); without it the suite is skipped.
private let e2eSocket: String? = {
    guard let path = ProcessInfo.processInfo.environment["LEO_SETUP_E2E_SOCKET"], !path.isEmpty else { return nil }
    let real = (NSHomeDirectory() as NSString).appendingPathComponent(".leo/state/leo.sock")
    return path == real ? nil : path
}()

@Suite(.enabled(if: e2eSocket != nil))
struct LeoSetupExecutorE2ETests {
    private func clients() throws -> (daemon: LeoSocketDaemonClient, config: any LeoConfigClient) {
        let path = try #require(e2eSocket)
        let daemon = LeoSocketDaemonClient(socketPath: path, transport: CurlSocketTransport())
        return (daemon, try #require(daemon.configClient()))
    }

    private func existing(_ config: any LeoConfigClient, _ daemon: LeoSocketDaemonClient) async throws -> LeoSetupExisting {
        let agents = Set(try await daemon.listAgents().map(\.name))
        return LeoSetupExisting(
            templates: try await config.collection("templates").items, agentNames: agents, delegation: try await config.delegation()
        )
    }

    @Test("setup writes real templates over a non-git folder, spawns, and a re-run adds nothing")
    func setupAgainstARealDaemon() async throws {
        let (daemon, config) = try clients()
        let suffix = String(UInt32.random(in: 0...99_999))
        let folder = NSTemporaryDirectory() + "leo-setup-e2e-\(suffix)"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }

        let plan = leoSetupPlan(statuses: [.claude: .ready(version: nil)], tier: .balanced, useCases: [.coding])
        let agent = LeoSetupAgentSpec(name: "e2e-\(suffix)", folder: folder, template: "coding")
        let before = try await existing(config, daemon)
        let writes = leoSetupWrites(plan: plan, existing: before, agent: agent)
        let executor = LeoSetupExecutor(client: config, spawn: { try await daemon.spawn($0) })

        let outcome = await executor.run(writes, progress: { _, _ in })
        #expect(outcome.failure == nil, "\(outcome.failure?.message ?? "")")
        #expect(outcome.isComplete)
        #expect(outcome.agent?.name == "e2e-\(suffix)")

        let items = try await config.collection("templates").items
        let coding = try #require(items.first { $0.name == "coding" })
        #expect(coding.values["harness"] == .string("claude"))
        #expect(coding.values["harness_options"]?.objectValue?["permission_mode"] == .string("acceptEdits"))
        let derived = try #require(items.first { $0.name == "e2e-\(suffix)" })
        #expect(derived.values["workspace"] == .string(folder))
        #expect(derived.values["harness_options"]?.objectValue?["permission_mode"] == .string("acceptEdits"))

        let after = try await existing(config, daemon)
        let again = leoSetupWrites(plan: plan, existing: after)
        // Without a delegation block the delegation writes can't land, so they recur.
        let recurring = again.filter { $0.phase != .kept && ($0.phase != .delegation || after.delegationConfigured) }
        #expect(recurring.isEmpty, "\(recurring)")
        if after.delegationConfigured {
            let delegation = try await config.delegation()
            let cells = try #require(delegation.profiles.first { $0.name == "balanced" }).roles
            #expect(cells.keys.sorted() == ["explore", "implement", "plan", "review"])
        } else {
            #expect(outcome.delegationUnavailable)
        }
    }
}
