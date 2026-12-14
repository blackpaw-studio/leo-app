import Foundation

public protocol LeoDaemonClient: LeoMoveJobClient {
    func listAgents() async throws -> [LeoAgent]
    func spawn(_ request: LeoSpawnRequest) async throws -> LeoAgent
    func start(_ name: String) async throws
    func stop(_ name: String, wakeOnMessage: Bool?) async throws
    func restart(_ name: String) async throws -> LeoAgent
    func reset(_ name: String) async throws
    func setTemplate(_ name: String, template: String) async throws
    func rename(_ name: String, newName: String) async throws -> LeoAgent
    func delete(_ name: String, force: Bool?, deleteBranch: Bool?) async throws
    func deletePlan(_ name: String) async throws -> LeoDeletePlan
    func logs(_ name: String, lines: Int?) async throws -> String
    func templates() async throws -> [LeoTemplate]
    func templates(host: LeoHostID) async throws -> [LeoTemplate]
    func version() async throws -> String
    func listAgents(host: LeoHostID) async throws -> [LeoAgent]
    func spawn(_ request: LeoSpawnRequest, host: LeoHostID) async throws -> LeoAgent
    func start(_ name: String, host: LeoHostID) async throws
    func stop(_ name: String, host: LeoHostID, wakeOnMessage: Bool?) async throws
    func restart(_ name: String, host: LeoHostID) async throws -> LeoAgent
    func reset(_ name: String, host: LeoHostID) async throws
    func setTemplate(_ name: String, host: LeoHostID, template: String) async throws
    func rename(_ name: String, host: LeoHostID, newName: String) async throws -> LeoAgent
    func delete(_ name: String, host: LeoHostID, force: Bool?, deleteBranch: Bool?) async throws
    func deletePlan(_ name: String, host: LeoHostID) async throws -> LeoDeletePlan
    func logs(_ name: String, host: LeoHostID, lines: Int?) async throws -> String
    /// Operator control routes (B-262); socket-served from leo 0.35.
    func message(_ name: String, text: String) async throws -> LeoMessageDelivery
    func interrupt(_ name: String) async throws
    func compact(_ name: String, instructions: String?) async throws
    func clear(_ name: String) async throws
    /// B-283 (`agent_environments`): the configured names and template
    /// defaults, and an agent's override (empty clears it; the agent restarts).
    func environmentCatalog() async throws -> LeoEnvironmentCatalog
    func setEnvironments(_ name: String, names: [String]) async throws
    /// One CPU, memory and disk sample of the daemon's machine (`machine_stats`).
    func machineStats() async throws -> LeoMachineStats
    /// The daemon's JSON config API (`config_api`), when this client can
    /// reach it. Nil for a client with no such route.
    func configClient() -> (any LeoConfigClient)?
    /// Acting as an account on this daemon's machine (socket-only routes; the
    /// token never leaves that machine). Errors the daemon names come back
    /// as `LeoCredentialRemoteError`; a daemon without the routes answers 404.
    func credentialAccounts(kind: LeoPluginCredentialKind?) async throws -> [LeoCredentialAccount]
    func credentialCheck(kind: LeoPluginCredentialKind, dir: String) async throws
    func credentialFetch(_ request: LeoCredentialFetchRequest) async throws -> LeoCredentialFetchReply
    /// Tells the daemon the Mac is at the keyboard, so it holds iOS pushes for
    /// `ttl` seconds; `deletePresence` withdraws it. A daemon without the
    /// routes throws `LeoPresenceError.unsupported`.
    func putPresence(clientID: UUID, ttl: TimeInterval) async throws
    func deletePresence(clientID: UUID) async throws
    /// Asks whether the daemon has the presence routes without claiming
    /// anything: returns normally when it does, throws `LeoPresenceError.unsupported`
    /// when it doesn't.
    func probePresence() async throws
}

/// B-324 (`agent_move`): start a move or copy of `name`; the daemon runs it as
/// a job. `moveJob(id:)` reports the job's progress and outcome. The socket
/// and web clients both answer it, so `LeoAgentMover` follows either.
public protocol LeoMoveJobClient: Sendable {
    func startMove(_ name: String, _ request: LeoMoveRequest) async throws -> LeoMoveJob
    func moveJob(id: String) async throws -> LeoMoveJob
}

/// Default host-scoped implementations: every daemon socket now represents
/// exactly one host (no more per-host prefixed routes), so any call
/// scoped to a non-local host simply has nothing to route to yet -- app-owned
/// SSH tunnels (see `LeoHostSelection`) are what will eventually give a
/// remote host its own socket path and its own `LeoDaemonClient` instance.
extension LeoDaemonClient {
    public func templates() async throws -> [LeoTemplate] { throw LeoDaemonError.transport("Daemon templates are unavailable") }
    public func templates(host: LeoHostID) async throws -> [LeoTemplate] {
        try requireLocal(host)
        return try await templates()
    }
    public func version() async throws -> String { throw LeoDaemonError.transport("Daemon version is unavailable") }
    public func message(_ name: String, text: String) async throws -> LeoMessageDelivery { throw LeoDaemonError.transport("Agent control is unavailable") }
    public func interrupt(_ name: String) async throws { throw LeoDaemonError.transport("Agent control is unavailable") }
    public func compact(_ name: String, instructions: String?) async throws { throw LeoDaemonError.transport("Agent control is unavailable") }
    public func clear(_ name: String) async throws { throw LeoDaemonError.transport("Agent control is unavailable") }
    public func environmentCatalog() async throws -> LeoEnvironmentCatalog { throw LeoDaemonError.transport("Environments are unavailable") }
    public func setEnvironments(_ name: String, names: [String]) async throws { throw LeoDaemonError.transport("Environments are unavailable") }
    public func machineStats() async throws -> LeoMachineStats { throw LeoDaemonError.transport("Machine stats are unavailable") }
    public func configClient() -> (any LeoConfigClient)? { nil }
    public func credentialAccounts(kind: LeoPluginCredentialKind?) async throws -> [LeoCredentialAccount] { throw LeoDaemonError.transport("Remote accounts are unavailable") }
    public func credentialCheck(kind: LeoPluginCredentialKind, dir: String) async throws { throw LeoDaemonError.transport("Remote accounts are unavailable") }
    public func credentialFetch(_ request: LeoCredentialFetchRequest) async throws -> LeoCredentialFetchReply { throw LeoDaemonError.transport("Remote accounts are unavailable") }
    public func putPresence(clientID: UUID, ttl: TimeInterval) async throws { throw LeoPresenceError.unsupported }
    public func deletePresence(clientID: UUID) async throws { throw LeoPresenceError.unsupported }
    public func probePresence() async throws { throw LeoPresenceError.unsupported }
    public func startMove(_ name: String, _ request: LeoMoveRequest) async throws -> LeoMoveJob { throw LeoDaemonError.transport("Agent moves are unavailable") }
    public func moveJob(id: String) async throws -> LeoMoveJob { throw LeoDaemonError.transport("Agent moves are unavailable") }

    private func requireLocal(_ host: LeoHostID) throws {
        guard host == .local else { throw LeoDaemonError.hostUnavailable("Remote hosts are unavailable") }
    }
    public func listAgents(host: LeoHostID) async throws -> [LeoAgent] { try requireLocal(host); return try await listAgents() }
    public func spawn(_ request: LeoSpawnRequest, host: LeoHostID) async throws -> LeoAgent { try requireLocal(host); return try await spawn(request) }
    public func start(_ name: String, host: LeoHostID) async throws { try requireLocal(host); try await start(name) }
    public func stop(_ name: String, host: LeoHostID, wakeOnMessage: Bool?) async throws { try requireLocal(host); try await stop(name, wakeOnMessage: wakeOnMessage) }
    public func restart(_ name: String, host: LeoHostID) async throws -> LeoAgent { try requireLocal(host); return try await restart(name) }
    public func reset(_ name: String, host: LeoHostID) async throws { try requireLocal(host); try await reset(name) }
    public func setTemplate(_ name: String, host: LeoHostID, template: String) async throws { try requireLocal(host); try await setTemplate(name, template: template) }
    public func rename(_ name: String, host: LeoHostID, newName: String) async throws -> LeoAgent { try requireLocal(host); return try await rename(name, newName: newName) }
    public func delete(_ name: String, host: LeoHostID, force: Bool?, deleteBranch: Bool?) async throws { try requireLocal(host); try await delete(name, force: force, deleteBranch: deleteBranch) }
    public func deletePlan(_ name: String, host: LeoHostID) async throws -> LeoDeletePlan { try requireLocal(host); return try await deletePlan(name) }
    public func logs(_ name: String, host: LeoHostID, lines: Int?) async throws -> String { try requireLocal(host); return try await logs(name, lines: lines) }
}

public protocol LeoDaemonTransport: Sendable {
    func send(_ request: LeoHTTPRequest, socketPath: String, timeout: TimeInterval) async throws -> LeoHTTPResponse
}

/// Bound to a single unix socket -- every route is unprefixed. Remote hosts
/// get their own socket path (an app-owned SSH tunnel) and their own
/// `LeoSocketDaemonClient` instance rather than a per-host prefixed route.
public struct LeoSocketDaemonClient: LeoDaemonClient {
    public let socketPath: String
    public let defaultTimeout: TimeInterval
    public let mutationTimeout: TimeInterval
    /// Internal so the section-layout conformance can reuse it.
    let transport: any LeoDaemonTransport

    public init(socketPath: String,
                defaultTimeout: TimeInterval = LeoConnectionTimeouts.listAndState,
                mutationTimeout: TimeInterval = 30,
                transport: any LeoDaemonTransport) {
        self.socketPath = socketPath
        self.defaultTimeout = defaultTimeout
        self.mutationTimeout = mutationTimeout
        self.transport = transport
    }

    public func listAgents() async throws -> [LeoAgent] { try await value("GET", "/agents/list") }
    public func spawn(_ request: LeoSpawnRequest) async throws -> LeoAgent {
        let response = try await checked("POST", "/agents/spawn", body: try LeoEnvironmentsWire.spawnBody(request), timeout: mutationTimeout)
        do { return try LeoDaemonEnvelope<LeoAgent>.decode(response.body).value() } catch let error as LeoDaemonError { throw Self.map(error) }
    }
    public func start(_ name: String) async throws { try await okay("POST", try route(name, "start")) }
    public func stop(_ name: String, wakeOnMessage: Bool? = nil) async throws {
        let body = try wakeOnMessage.map { try JSONEncoder().encode(["wake_on_message": $0]) }
        try await okay("POST", try route(name, "stop"), body: body)
    }
    public func restart(_ name: String) async throws -> LeoAgent { try await value("POST", try route(name, "restart")) }
    public func reset(_ name: String) async throws { try await okay("POST", try route(name, "reset")) }
    public func setTemplate(_ name: String, template: String) async throws {
        let query = try URLQueryItem(name: "template", value: template).percentEncodedValue()
        try await okay("POST", try route(name, "set-template") + "?template=" + query)
    }
    public func rename(_ name: String, newName: String) async throws -> LeoAgent { try await value("POST", try route(name, "rename"), body: try JSONEncoder().encode(["new_name": newName])) }
    public func delete(_ name: String, force: Bool? = nil, deleteBranch: Bool? = nil) async throws {
        var values: [String: Bool] = [:]
        if let force { values["force"] = force }
        if let deleteBranch { values["delete_branch"] = deleteBranch }
        try await okay("DELETE", try route(name), body: values.isEmpty ? nil : try JSONEncoder().encode(values), timeout: mutationTimeout)
    }
    public func deletePlan(_ name: String) async throws -> LeoDeletePlan { try await value("GET", try route(name, "delete-plan")) }
    public func logs(_ name: String, lines: Int? = nil) async throws -> String {
        let suffix = lines.map { "?lines=\($0)" } ?? ""
        struct Logs: Decodable, Sendable { let output: String }
        return try await value("GET", try route(name, "logs") + suffix, as: Logs.self).output
    }

    public func message(_ name: String, text: String) async throws -> LeoMessageDelivery {
        try await send(LeoControlWire.socket.messageRequest(name: name, text: text)) { try LeoControlWire.delivery(from: $0) }
    }
    public func interrupt(_ name: String) async throws { try await send(LeoControlWire.socket.request(.interrupt, name: name)) { _ in } }
    public func compact(_ name: String, instructions: String?) async throws {
        try await send(LeoControlWire.socket.compactRequest(name: name, instructions: instructions)) { _ in }
    }
    public func clear(_ name: String) async throws { try await send(LeoControlWire.socket.request(.clear, name: name)) { _ in } }

    public func startMove(_ name: String, _ request: LeoMoveRequest) async throws -> LeoMoveJob {
        try await moveCall("POST", try route(name, "move"), body: try JSONEncoder().encode(request), unsupportedWhenUnparsed: true)
    }

    public func moveJob(id: String) async throws -> LeoMoveJob {
        try await moveCall("GET", "/moves/\(try Self.pathSegment(id))", unsupportedWhenUnparsed: false)
    }

    /// The move routes answer a bare `JobStatus` (no envelope), and refuse with
    /// `{"error":code,"message":text}`.
    private func moveCall(_ method: String, _ path: String, body: Data? = nil, unsupportedWhenUnparsed: Bool) async throws -> LeoMoveJob {
        let response = try await transport.send(
            LeoHTTPRequest(method: method, path: path, body: body), socketPath: socketPath, timeout: mutationTimeout
        )
        guard (200..<300).contains(response.status) else {
            if let refusal = LeoMoveWire.refusal(status: response.status, body: response.body) { throw refusal }
            if unsupportedWhenUnparsed, response.status == 404 {
                throw LeoDaemonError.daemon(code: LeoMoveWire.notFoundCode, message: LeoMoveWire.unsupportedMessage, matches: [])
            }
            throw Self.controlError(response)
        }
        do { return try JSONDecoder().decode(LeoMoveJob.self, from: response.body) } catch { throw LeoDaemonError.decoding(String(describing: error)) }
    }

    public func putPresence(clientID: UUID, ttl: TimeInterval) async throws {
        try await presenceCall("PUT", LeoPresenceWire.root, body: LeoPresenceWire.putBody(clientID: clientID, ttl: ttl))
    }

    public func deletePresence(clientID: UUID) async throws {
        try await presenceCall("DELETE", LeoPresenceWire.path(for: clientID))
    }

    public func probePresence() async throws {
        try await presenceCall("GET", LeoPresenceWire.root)
    }

    /// 404 and 405 mean a daemon older than the presence routes.
    private func presenceCall(_ method: String, _ path: String, body: Data? = nil) async throws {
        let response = try await transport.send(
            LeoHTTPRequest(method: method, path: path, body: body), socketPath: socketPath, timeout: defaultTimeout
        )
        if response.status == 404 || response.status == 405 { throw LeoPresenceError.unsupported }
        guard (200..<300).contains(response.status) else { throw Self.controlError(response) }
    }

    public func templates() async throws -> [LeoTemplate] { try await value("GET", "/templates") }
    public func machineStats() async throws -> LeoMachineStats { try await value("GET", "/machine") }
    /// The upstream request may take 30 s on the daemon, so this outlasts it.
    public static let credentialFetchTimeout: TimeInterval = 35

    public func credentialAccounts(kind: LeoPluginCredentialKind?) async throws -> [LeoCredentialAccount] {
        let query = kind.map { "?kind=\($0.rawValue)" } ?? ""
        return try LeoCredentialWire.accounts(try await checked("GET", "/credentials/accounts" + query).body)
    }

    public func credentialCheck(kind: LeoPluginCredentialKind, dir: String) async throws {
        let body = try LeoCredentialWire.checkBody(kind: kind, dir: dir)
        try LeoCredentialWire.check(try await checked("POST", "/credentials/check", body: body, timeout: mutationTimeout).body)
    }

    public func credentialFetch(_ request: LeoCredentialFetchRequest) async throws -> LeoCredentialFetchReply {
        let response = try await checked("POST", "/credentials/fetch", body: try request.wireBody(), timeout: Self.credentialFetchTimeout)
        return try LeoCredentialWire.fetch(response.body)
    }

    public func configClient() -> (any LeoConfigClient)? {
        LeoConfigHTTPClient(
            prefix: LeoConfigHTTPClient.socketPrefix,
            transport: LeoSocketChatTransport(socketPath: socketPath, transport: transport),
            defaultTimeout: defaultTimeout, mutationTimeout: mutationTimeout
        )
    }

    public func environmentCatalog() async throws -> LeoEnvironmentCatalog {
        let names = try await checked("GET", LeoEnvironmentsWire.catalogRoute)
        let templates = try await checked("GET", LeoEnvironmentsWire.templatesRoute)
        return LeoEnvironmentCatalog(
            names: try LeoEnvironmentsWire.catalogNames(names.body),
            templateDefaults: try LeoEnvironmentsWire.templateDefaults(templates.body)
        )
    }

    public func setEnvironments(_ name: String, names: [String]) async throws {
        let response = try await checked(
            "POST", try route(name, LeoEnvironmentsWire.agentAction), body: try LeoEnvironmentsWire.setBody(names), timeout: mutationTimeout
        )
        do { try LeoDaemonEnvelope<LeoEmpty>.decode(response.body).expectOK() } catch let error as LeoDaemonError { throw Self.map(error) }
    }
    public func version() async throws -> String {
        struct Version: Decodable, Sendable { let version: String }
        return try await value("GET", "/version", as: Version.self).version
    }

    /// Detects the flavor of the daemon on `socketPath` from `GET /health`.
    /// Validates both the HTTP status (`send` already throws on a non-2xx/
    /// unparseable response) and the envelope's `ok` flag -- a `{ok:false}`
    /// (or a response that fails to parse) is always treated as `.legacy`.
    public static func detectFlavor(socketPath: String, transport: any LeoDaemonTransport) async -> LeoAPIFlavor {
        struct Health: Decodable { let ok: Bool; struct Data: Decodable { let version: String }; let data: Data? }
        guard let response = try? await transport.send(.init(method: "GET", path: "/health"), socketPath: socketPath, timeout: 5),
              (200..<300).contains(response.status),
              let health = try? JSONDecoder().decode(Health.self, from: response.body),
              health.ok, let data = health.data else { return .legacy }
        return .select(version: data.version)
    }

    private func route(_ name: String, _ action: String? = nil) throws -> String {
        let segment = try Self.pathSegment(name)
        return "/agents/\(segment)" + (action.map { "/\($0)" } ?? "")
    }

    public static func pathSegment(_ name: String) throws -> String {
        guard !name.isEmpty else { throw LeoDaemonError.decoding("Agent name is empty") }
        let allowed = CharacterSet.alphanumerics.union(CharacterSet(charactersIn: "-._~"))
        guard let encoded = name.addingPercentEncoding(withAllowedCharacters: allowed) else {
            throw LeoDaemonError.decoding("Cannot encode agent name")
        }
        return encoded
    }

    private func value<T: Decodable & Sendable>(_ method: String, _ path: String, body: Data? = nil, timeout: TimeInterval? = nil, as: T.Type = T.self) async throws -> T {
        let response = try await transport.send(LeoHTTPRequest(method: method, path: path, body: body), socketPath: socketPath, timeout: timeout ?? defaultTimeout)
        let envelope = try LeoDaemonEnvelope<T>.decode(response.body)
        do { return try envelope.value() } catch let error as LeoDaemonError { throw Self.map(error) }
    }

    private func okay(_ method: String, _ path: String, body: Data? = nil, timeout: TimeInterval? = nil) async throws {
        let response = try await transport.send(LeoHTTPRequest(method: method, path: path, body: body), socketPath: socketPath, timeout: timeout ?? defaultTimeout)
        do { try LeoDaemonEnvelope<LeoEmpty>.decode(response.body).expectOK() } catch let error as LeoDaemonError { throw Self.map(error) }
    }

    /// A control POST built by the shared wire. The control routes' errors
    /// carry no envelope `code`, so a non-2xx is named by its HTTP status;
    /// the daemon's own message is kept.
    private func send<T>(_ request: LeoHTTPRequest, _ parse: (LeoHTTPResponse) throws -> T) async throws -> T {
        let response = try await transport.send(request, socketPath: socketPath, timeout: mutationTimeout)
        do { return try parse(try LeoControlWire.checked(response)) } catch let error as LeoDaemonError { throw Self.map(error) }
    }

    /// A request whose non-2xx is reported by the daemon's own message
    /// (else "HTTP n"), whatever the code. Returns the 2xx response.
    private func checked(_ method: String, _ path: String, body: Data? = nil, timeout: TimeInterval? = nil) async throws -> LeoHTTPResponse {
        let response = try await transport.send(
            LeoHTTPRequest(method: method, path: path, body: body), socketPath: socketPath, timeout: timeout ?? defaultTimeout
        )
        guard (200..<300).contains(response.status) else { throw Self.controlError(response) }
        return response
    }

    private static func controlError(_ response: LeoHTTPResponse) -> LeoDaemonError {
        map(LeoControlWire.error(from: response))
    }

    public static func controlCode(forStatus status: Int) -> String { LeoControlWire.code(forStatus: status) }

    private static func map(_ error: LeoDaemonError) -> LeoDaemonError {
        if case .daemon(let code, let message, _) = error, code == "host_unavailable" { return .hostUnavailable(message) }
        if case .daemon(let code, let message, _) = error, code == "host_unknown" { return .hostUnknown(message) }
        return error
    }
}

private struct LeoEmpty: Decodable, Sendable {}

private extension URLQueryItem {
    func percentEncodedValue() throws -> String {
        guard let value, let encoded = value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else {
            throw LeoDaemonError.decoding("Cannot encode query parameter")
        }
        return encoded.replacingOccurrences(of: "+", with: "%2B").replacingOccurrences(of: "&", with: "%26")
    }
}
