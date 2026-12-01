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
        guard let split = data.lastIndex(of: 10), let status = String(bytes: data[data.index(after: split)...], encoding: .utf8).flatMap(Int.init) else {
            throw LeoDaemonError.transport("curl produced no status")
        }
        return LeoHTTPResponse(status: status, body: data[..<split])
    }
}

/// Drives the executor against a scratch daemon, the way the app will. Set
/// `LEO_SETUP_E2E_SOCKET` to the socket of an isolated daemon (never the real
/// one); without it the suite is skipped.
/// The scratch-daemon socket named by `LEO_SETUP_E2E_SOCKET`, or nil when it is
/// unset or unsafe. Both paths are symlink-resolved and standardised before
/// comparing, so a link to the real socket can't slip past; the socket must sit
/// under the temp directory, `/tmp` or `/private/tmp` (the same place on macOS). The real socket is
/// `<home>/.leo/state/leo.sock`, or the `LEO_HOME`/`LEO_SOCKET_PATH` overrides.
func leoE2ESocketGuard(
    _ raw: String?, home: String = NSHomeDirectory(), environment: [String: String] = ProcessInfo.processInfo.environment,
    temporaryDirectory: String = NSTemporaryDirectory()
) -> String? {
    func resolved(_ path: String) -> String { URL(fileURLWithPath: path).resolvingSymlinksInPath().standardizedFileURL.path }
    guard let raw, !raw.isEmpty else { return nil }
    var production = [(home as NSString).appendingPathComponent(".leo/state/leo.sock")]
    if let leoHome = environment["LEO_HOME"], !leoHome.isEmpty { production.append((leoHome as NSString).appendingPathComponent("state/leo.sock")) }
    if let override = environment["LEO_SOCKET_PATH"], !override.isEmpty { production.append(override) }
    let path = resolved(raw)
    guard !production.map(resolved).contains(path) else { return nil }
    let allowedRoots = [temporaryDirectory, "/tmp", "/private/tmp"].map(resolved)
    guard allowedRoots.contains(where: { path.hasPrefix($0 + "/") }) else { return nil }
    return path
}

private let e2eSocket = leoE2ESocketGuard(ProcessInfo.processInfo.environment["LEO_SETUP_E2E_SOCKET"])

struct LeoE2ESocketGuardTests {
    private let root: String
    private let home: String

    init() throws {
        root = NSTemporaryDirectory() + "leo-guard-\(UInt32.random(in: 0...999_999))"
        home = root + "/home"
        try FileManager.default.createDirectory(atPath: home + "/.leo/state", withIntermediateDirectories: true)
        FileManager.default.createFile(atPath: home + "/.leo/state/leo.sock", contents: nil)
    }

    private func guarded(_ path: String, environment: [String: String] = [:]) -> String? {
        leoE2ESocketGuard(path, home: home, environment: environment, temporaryDirectory: root)
    }

    @Test("the real socket, a symlink to it, and a dot-dot path to it are all refused")
    func refusesTheRealSocket() throws {
        let real = home + "/.leo/state/leo.sock"
        defer { try? FileManager.default.removeItem(atPath: root) }
        try FileManager.default.createSymbolicLink(atPath: root + "/alias.sock", withDestinationPath: real)
        #expect(guarded(real) == nil)
        #expect(guarded(root + "/alias.sock") == nil)
        #expect(guarded(root + "/home/../home/.leo/state/leo.sock") == nil)
    }

    @Test("LEO_HOME and LEO_SOCKET_PATH locations are refused too")
    func refusesOverrides() {
        defer { try? FileManager.default.removeItem(atPath: root) }
        #expect(guarded(root + "/lh/state/leo.sock", environment: ["LEO_HOME": root + "/lh"]) == nil)
        #expect(guarded(root + "/custom.sock", environment: ["LEO_SOCKET_PATH": root + "/custom.sock"]) == nil)
    }

    @Test("a socket outside the temp directory is refused; one inside is accepted")
    func requiresTemporaryDirectory() {
        defer { try? FileManager.default.removeItem(atPath: root) }
        #expect(guarded("/Users/someone/.leo/state/leo.sock") == nil)
        #expect(guarded("/var/run/leo.sock") == nil)
        #expect(guarded(root + "/scratch/leo.sock") != nil)
        #expect(guarded(nil as String? ?? "") == nil)
    }
}

/// Drives the executor against a scratch daemon, the way the app will. Set
/// `LEO_SETUP_E2E_SOCKET` to the socket of an isolated daemon (never the real
/// one); without it the suite is skipped.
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

    /// Works on every leo that has the config API: templates by add then PUT,
    /// delegation only when the scratch config already has a `delegation:` block
    /// (older daemons skip it visibly), and an add-only re-run.
    @Test("setup writes real templates and delegation cells, and a re-run adds nothing")
    func setupAgainstARealDaemon() async throws {
        let (daemon, config) = try clients()
        let plan = leoSetupPlan(statuses: [.claude: .ready(version: nil)], tier: .balanced, useCases: [.coding])
        let writes = leoSetupWrites(plan: plan, existing: try await existing(config, daemon))
        let outcome = await LeoSetupExecutor(client: config, spawn: { try await daemon.spawn($0) }).run(writes, progress: { _, _ in })
        #expect(outcome.failure == nil, "\(outcome.failure?.message ?? "")")
        #expect(outcome.isComplete)

        let coding = try #require(try await config.collection("templates").items.first { $0.name == "coding" })
        #expect(coding.values["harness"] == .string("claude"))
        #expect(coding.values["harness_options"]?.objectValue?["permission_mode"] == .string("acceptEdits"))

        let after = try await existing(config, daemon)
        let recurring = leoSetupWrites(plan: plan, existing: after).filter { $0.phase != .kept && ($0.phase != .delegation || after.delegationConfigured) }
        #expect(recurring.isEmpty, "\(recurring)")
        if after.delegationConfigured {
            let cells = try #require(try await config.delegation().profiles.first { $0.name == "balanced" }).roles
            #expect(cells.keys.sorted() == ["explore", "implement", "plan", "review"])
        } else {
            #expect(outcome.delegationUnavailable)
        }
    }
}

/// Needs leo 0.91.0 or newer: (a) `POST /config/delegation/profiles` creates an
/// absent `delegation:` block and activates the profile, (b) spawn accepts
/// `workspace`. Verified against leo 0.91.0. Run it against a fresh scratch daemon
/// (no `delegation:` block, no agents: `seed-demo-fleet.sh up-empty`) with both
/// `LEO_SETUP_E2E_SOCKET` and `LEO_SETUP_E2E_NEW_DAEMON=1`. It is skipped unless
/// both are set, and fails its precondition on a daemon that already has delegation.
@Suite(.enabled(if: e2eSocket != nil && ProcessInfo.processInfo.environment["LEO_SETUP_E2E_NEW_DAEMON"] == "1"))
struct LeoSetupExecutorNewDaemonE2ETests {
    @Test("a fresh daemon gets the delegation block via the profile, and the agent runs in the chosen folder")
    func freshDaemonWithWorkspaceSpawn() async throws {
        let path = try #require(e2eSocket)
        let daemon = LeoSocketDaemonClient(socketPath: path, transport: CurlSocketTransport())
        let config = try #require(daemon.configClient())
        let suffix = String(UInt32.random(in: 0...99_999))
        let folder = NSTemporaryDirectory() + "leo-setup-e2e-\(suffix)"
        try FileManager.default.createDirectory(atPath: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(atPath: folder) }

        let plan = leoSetupPlan(statuses: [.claude: .ready(version: nil)], tier: .balanced, useCases: [.coding])
        let before = LeoSetupExisting(templates: try await config.collection("templates").items, agentNames: [], delegation: try await config.delegation())
        #expect(!before.delegationConfigured)
        let agent = LeoSetupAgentSpec(name: "e2e-\(suffix)", folder: folder, template: "coding")
        let writes = leoSetupWrites(plan: plan, existing: before, agent: agent)
        let outcome = await LeoSetupExecutor(client: config, spawn: { try await daemon.spawn($0) }).run(writes, progress: { _, _ in })
        #expect(outcome.failure == nil, "\(outcome.failure?.message ?? "")")
        #expect(outcome.isComplete && !outcome.delegationUnavailable)

        let delegation = try await config.delegation()
        #expect(delegation.configured && delegation.activeProfile == "balanced")
        #expect(try #require(delegation.profiles.first { $0.name == "balanced" }).roles.keys.sorted() == ["explore", "implement", "plan", "review"])
        let spawned = try #require(outcome.agent)
        #expect(spawned.workspace.map { URL(fileURLWithPath: $0).resolvingSymlinksInPath().path } == URL(fileURLWithPath: folder).resolvingSymlinksInPath().path)
    }
}
