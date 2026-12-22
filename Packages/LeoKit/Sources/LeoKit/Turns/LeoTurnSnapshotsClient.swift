import Foundation

/// Why a turn route refused. Any other failure stays a `LeoDaemonError`.
public enum LeoTurnError: Error, Equatable, Sendable {
    /// The turn's paths changed since it ended; nothing was written.
    case drifted(paths: [String])
    /// The restore failed midway; `paths` weren't restored.
    case partial(paths: [String])
    case notUndoable
    case notRedoable
    case running
    case unsupported(reason: String)
}

extension LeoTurnError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .drifted: "Files changed since this turn ended."
        case .partial: "Some files couldn't be restored."
        case .notUndoable: "This turn can't be undone."
        case .notRedoable: "This undo can't be redone."
        case .running: "This turn is still running."
        case .unsupported: "Turn snapshots aren't available for this agent."
        }
    }
}

/// The daemon's turn routes over the socket or the web listener.
public protocol LeoTurnSnapshotsClient: Sendable {
    /// `GET /agents/{name}/turns`.
    func turns(agent: String) async throws -> LeoTurnList
    /// `POST /agents/{name}/turns/{seq}/undo`; returns the updated turn.
    func undoTurn(agent: String, seq: Int) async throws -> LeoTurnSnapshot
    /// `POST /agents/{name}/turns/{seq}/redo`; returns the updated turn.
    func redoTurn(agent: String, seq: Int) async throws -> LeoTurnSnapshot
}

/// The turn routes over any transport; the socket serves them unprefixed,
/// the web listener under `/api/v1`.
public struct LeoTurnSnapshotsHTTPClient: LeoTurnSnapshotsClient {
    public let prefix: String
    public let defaultTimeout: TimeInterval
    public let mutationTimeout: TimeInterval
    private let transport: any LeoChatTransport

    public init(prefix: String, transport: any LeoChatTransport, defaultTimeout: TimeInterval = 10, mutationTimeout: TimeInterval = 30) {
        self.prefix = prefix
        self.transport = transport
        self.defaultTimeout = defaultTimeout
        self.mutationTimeout = mutationTimeout
    }

    private struct TurnResult: Decodable, Sendable { let turn: LeoTurnSnapshot }

    public func turns(agent: String) async throws -> LeoTurnList {
        try await send("GET", path(agent), timeout: defaultTimeout)
    }

    public func undoTurn(agent: String, seq: Int) async throws -> LeoTurnSnapshot {
        try await change(agent: agent, seq: seq, action: "undo")
    }

    public func redoTurn(agent: String, seq: Int) async throws -> LeoTurnSnapshot {
        try await change(agent: agent, seq: seq, action: "redo")
    }

    private func path(_ agent: String) throws -> String {
        "\(prefix)/agents/\(try LeoSocketDaemonClient.pathSegment(agent))/turns"
    }

    private func change(agent: String, seq: Int, action: String) async throws -> LeoTurnSnapshot {
        let result: TurnResult = try await send("POST", "\(path(agent))/\(seq)/\(action)", timeout: mutationTimeout)
        return result.turn
    }

    private func send<Payload: Decodable & Sendable>(_ method: String, _ path: String, timeout: TimeInterval) async throws -> Payload {
        let response = try await transport.send(LeoHTTPRequest(method: method, path: path), timeout: timeout)
        guard (200..<300).contains(response.status) else { throw Self.error(response) }
        return try LeoDaemonEnvelope<Payload>.decode(response.body).value()
    }

    /// A refusal's own fields, at the top level or inside `data`.
    private struct Refusal: Decodable {
        struct Detail: Decodable {
            let paths: [String]?
            let reason: String?
        }
        let code: String?
        let error: String?
        let paths: [String]?
        let reason: String?
        let data: Detail?
    }

    private static func error(_ response: LeoHTTPResponse) -> any Error {
        let refusal = try? JSONDecoder().decode(Refusal.self, from: response.body)
        let paths = refusal?.paths ?? refusal?.data?.paths ?? []
        switch refusal?.code {
        case "drifted": return LeoTurnError.drifted(paths: paths)
        case "partial": return LeoTurnError.partial(paths: paths)
        case "not_undoable": return LeoTurnError.notUndoable
        case "not_redoable": return LeoTurnError.notRedoable
        case "running": return LeoTurnError.running
        case "unsupported": return LeoTurnError.unsupported(reason: refusal?.reason ?? refusal?.data?.reason ?? "")
        default:
            return LeoDaemonError.daemon(
                code: refusal?.code ?? LeoSocketDaemonClient.controlCode(forStatus: response.status),
                message: refusal?.error ?? "HTTP \(response.status)",
                matches: []
            )
        }
    }
}

extension LeoSocketDaemonClient: LeoTurnSnapshotsClient {
    private var turnClient: LeoTurnSnapshotsHTTPClient {
        LeoTurnSnapshotsHTTPClient(
            prefix: LeoConfigHTTPClient.socketPrefix,
            transport: LeoSocketChatTransport(socketPath: socketPath, transport: transport),
            defaultTimeout: defaultTimeout, mutationTimeout: mutationTimeout
        )
    }

    public func turns(agent: String) async throws -> LeoTurnList { try await turnClient.turns(agent: agent) }
    public func undoTurn(agent: String, seq: Int) async throws -> LeoTurnSnapshot {
        try await turnClient.undoTurn(agent: agent, seq: seq)
    }
    public func redoTurn(agent: String, seq: Int) async throws -> LeoTurnSnapshot {
        try await turnClient.redoTurn(agent: agent, seq: seq)
    }
}

extension LeoWebDaemonClient: LeoTurnSnapshotsClient {
    private var turnClient: LeoTurnSnapshotsHTTPClient {
        LeoTurnSnapshotsHTTPClient(
            prefix: LeoConfigHTTPClient.webPrefix, transport: transport,
            defaultTimeout: defaultTimeout, mutationTimeout: mutationTimeout
        )
    }

    public func turns(agent: String) async throws -> LeoTurnList { try await turnClient.turns(agent: agent) }
    public func undoTurn(agent: String, seq: Int) async throws -> LeoTurnSnapshot {
        try await turnClient.undoTurn(agent: agent, seq: seq)
    }
    public func redoTurn(agent: String, seq: Int) async throws -> LeoTurnSnapshot {
        try await turnClient.redoTurn(agent: agent, seq: seq)
    }
}
