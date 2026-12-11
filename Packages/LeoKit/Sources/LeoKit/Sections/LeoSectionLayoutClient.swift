import Foundation

/// How a layout write fails beyond the daemon's own errors.
public enum LeoSectionLayoutError: Error, Equatable, Sendable {
    /// 409: `base_rev` was stale; `current` is the daemon's layout.
    case conflict(current: LeoSectionLayout)
    /// The retry after a conflict conflicted too; adopt `server` when known.
    case retryFailed(server: LeoSectionLayout?)
    /// The edit no longer fits the layout a 409 returned (its section was
    /// deleted, or it would break a limit). Nothing was retried; adopt `server`.
    case reapplyFailed(LeoSectionError, server: LeoSectionLayout)
}

extension LeoSectionLayoutError: LocalizedError {
    public var errorDescription: String? {
        switch self {
        case .conflict, .retryFailed, .reapplyFailed: "The sections changed on another device. Showing the latest."
        }
    }
}

/// The daemon's sidebar layout (`sidebar_layout`) over the socket or the web listener.
public protocol LeoSectionLayoutClient: Sendable {
    /// `GET /sidebar/layout`. Nil when the daemon has no layout to give: no such
    /// route (404, an old daemon) or a store that failed at boot (503, which
    /// still advertises `sidebar_layout`).
    func fetchLayout() async throws -> LeoSectionLayout?
    /// `PUT /sidebar/layout`. Throws `LeoSectionLayoutError.conflict` on a stale `baseRev`.
    func putLayout(baseRev: Int, sections: [LeoAgentSection]) async throws -> LeoSectionLayout
    /// `POST /sidebar/layout/apply-rules` (feature `section_rules`): files every
    /// ungrouped agent a rule places, and says what moved.
    func applySectionRules() async throws -> LeoSectionRulesResult
}

extension LeoSectionLayoutClient {
    /// A client with no apply route (a layout-only stand-in) reports the daemon unable.
    public func applySectionRules() async throws -> LeoSectionRulesResult {
        throw LeoDaemonError.hostUnavailable("This daemon can't apply section rules.")
    }
}

/// What `apply-rules` did: each agent filed and the sections it had to create.
public struct LeoSectionRulesResult: Decodable, Equatable, Sendable {
    public struct Placement: Decodable, Equatable, Sendable {
        public let agent: String
        public let section: String

        public init(agent: String, section: String) {
            self.agent = agent
            self.section = section
        }
    }

    public let placed: [Placement]
    public let createdSections: [String]

    public init(placed: [Placement], createdSections: [String]) {
        self.placed = placed
        self.createdSections = createdSections
    }

    enum CodingKeys: String, CodingKey {
        case placed
        case createdSections = "created_sections"
    }

    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            placed: try container.decodeIfPresent([Placement].self, forKey: .placed) ?? [],
            createdSections: try container.decodeIfPresent([String].self, forKey: .createdSections) ?? []
        )
    }
}

/// The layout routes over any transport; the socket serves them unprefixed,
/// the web listener under `/api/v1`.
public struct LeoSectionLayoutHTTPClient: LeoSectionLayoutClient {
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

    private static let noLayoutStatuses: Set<Int> = [404, 503]

    private var path: String { "\(prefix)/sidebar/layout" }

    public func fetchLayout() async throws -> LeoSectionLayout? {
        let response = try await transport.send(LeoHTTPRequest(method: "GET", path: path), timeout: defaultTimeout)
        if Self.noLayoutStatuses.contains(response.status) { return nil }
        return try Self.layout(response)
    }

    public func putLayout(baseRev: Int, sections: [LeoAgentSection]) async throws -> LeoSectionLayout {
        let body = try JSONEncoder().encode(LeoSectionLayoutPutBody(baseRev: baseRev, sections: sections))
        let response = try await transport.send(LeoHTTPRequest(method: "PUT", path: path, body: body), timeout: mutationTimeout)
        if response.status == 409, let current = try? LeoDaemonEnvelope<LeoSectionLayout>.decode(response.body).data {
            throw LeoSectionLayoutError.conflict(current: current)
        }
        return try Self.layout(response)
    }

    public func applySectionRules() async throws -> LeoSectionRulesResult {
        let response = try await transport.send(LeoHTTPRequest(method: "POST", path: path + "/apply-rules"), timeout: mutationTimeout)
        return try Self.decoded(response)
    }

    private static func layout(_ response: LeoHTTPResponse) throws -> LeoSectionLayout { try decoded(response) }

    /// The 2xx payload, else the daemon's own error (code and message kept).
    private static func decoded<Payload: Decodable & Sendable>(_ response: LeoHTTPResponse) throws -> Payload {
        let envelope = try? LeoDaemonEnvelope<Payload>.decode(response.body)
        guard (200..<300).contains(response.status) else {
            throw LeoDaemonError.daemon(
                code: envelope?.code ?? LeoSocketDaemonClient.controlCode(forStatus: response.status),
                message: envelope?.error ?? "HTTP \(response.status)",
                matches: envelope?.matches ?? []
            )
        }
        return try LeoDaemonEnvelope<Payload>.decode(response.body).value()
    }
}

extension LeoSocketDaemonClient: LeoSectionLayoutClient {
    private var sectionClient: LeoSectionLayoutHTTPClient {
        LeoSectionLayoutHTTPClient(
            prefix: LeoConfigHTTPClient.socketPrefix,
            transport: LeoSocketChatTransport(socketPath: socketPath, transport: transport),
            defaultTimeout: defaultTimeout, mutationTimeout: mutationTimeout
        )
    }

    public func fetchLayout() async throws -> LeoSectionLayout? { try await sectionClient.fetchLayout() }
    public func putLayout(baseRev: Int, sections: [LeoAgentSection]) async throws -> LeoSectionLayout {
        try await sectionClient.putLayout(baseRev: baseRev, sections: sections)
    }
    public func applySectionRules() async throws -> LeoSectionRulesResult { try await sectionClient.applySectionRules() }
}

extension LeoWebDaemonClient: LeoSectionLayoutClient {
    private var sectionClient: LeoSectionLayoutHTTPClient {
        LeoSectionLayoutHTTPClient(
            prefix: LeoConfigHTTPClient.webPrefix, transport: transport,
            defaultTimeout: defaultTimeout, mutationTimeout: mutationTimeout
        )
    }

    public func fetchLayout() async throws -> LeoSectionLayout? { try await sectionClient.fetchLayout() }
    public func putLayout(baseRev: Int, sections: [LeoAgentSection]) async throws -> LeoSectionLayout {
        try await sectionClient.putLayout(baseRev: baseRev, sections: sections)
    }
    public func applySectionRules() async throws -> LeoSectionRulesResult { try await sectionClient.applySectionRules() }
}

/// Applies one edit and writes it, re-applying it once on a 409.
public struct LeoSectionLayoutWriter: Sendable {
    public init() {}

    /// `current` is what the caller last saw. On a conflict the same edit is
    /// applied to the daemon's layout and sent once more; a second conflict
    /// throws `.retryFailed` with the daemon's newest layout. An edit that no
    /// longer fits the daemon's layout (its section was deleted, or it would
    /// break a limit) throws `.reapplyFailed` with that layout and sends no
    /// second request. An edit invalid against `current` throws its
    /// `LeoSectionError` before any request.
    public func apply(
        _ op: LeoSectionOperation, to current: LeoSectionLayout, via client: any LeoSectionLayoutClient
    ) async throws -> LeoSectionLayout {
        let proposed = try current.applying(op)
        do {
            return try await client.putLayout(baseRev: current.rev, sections: proposed.sections)
        } catch LeoSectionLayoutError.conflict(let server) {
            let reapplied: LeoSectionLayout
            do {
                reapplied = try server.applying(op)
            } catch {
                throw LeoSectionLayoutError.reapplyFailed(error, server: server)
            }
            do {
                return try await client.putLayout(baseRev: server.rev, sections: reapplied.sections)
            } catch LeoSectionLayoutError.conflict(let newest) {
                throw LeoSectionLayoutError.retryFailed(server: newest)
            }
        }
    }
}
