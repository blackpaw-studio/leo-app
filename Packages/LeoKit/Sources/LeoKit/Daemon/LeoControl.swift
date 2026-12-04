import Foundation

/// The four operator control verbs on `POST /agents/{name}/<verb>` (B-262).
public enum LeoControlVerb: String, CaseIterable, Sendable {
    case message, interrupt, compact, clear
}

/// How the daemon took a message: handed to the agent now, or queued for
/// when it can (a 202).
public enum LeoMessageDelivery: Equatable, Sendable {
    case delivered(transport: String?)
    case queued
}

extension LeoDaemonError {
    /// The daemon refused the token for the operator control routes (401/403).
    public var isControlDenial: Bool {
        guard case .daemon(let code, _, _) = self else { return false }
        return code == "unauthorized" || code == "forbidden"
    }
}

/// The request and response shape of the operator control routes, shared by
/// the unix-socket client (`/agents/…`) and the paired-device web client
/// (`/api/v1/agents/…`). Only the route prefix differs.
public struct LeoControlWire: Sendable {
    public let routePrefix: String

    public static let socket = LeoControlWire(routePrefix: "/agents")
    public static let web = LeoControlWire(routePrefix: "/api/v1/agents")

    public func request(_ verb: LeoControlVerb, name: String, body: Data? = nil) throws -> LeoHTTPRequest {
        LeoHTTPRequest(
            method: "POST",
            path: "\(routePrefix)/\(try LeoSocketDaemonClient.pathSegment(name))/\(verb.rawValue)",
            body: body
        )
    }

    public func messageRequest(name: String, text: String) throws -> LeoHTTPRequest {
        try request(.message, name: name, body: try JSONEncoder().encode(["text": text]))
    }

    public func compactRequest(name: String, instructions: String?) throws -> LeoHTTPRequest {
        try request(.compact, name: name, body: try instructions.map { try JSONEncoder().encode(["instructions": $0]) })
    }

    /// How the daemon took a message: a 202 or `queued:true` is queued.
    public static func delivery(from response: LeoHTTPResponse) throws -> LeoMessageDelivery {
        struct Reply: Decodable, Sendable { let transport: String?; let queued: Bool? }
        if response.status == 202 { return .queued }
        let reply = try LeoDaemonEnvelope<Reply>.decode(response.body).value()
        return reply.queued == true ? .queued : .delivered(transport: reply.transport)
    }

    /// Checks a control response: non-2xx is named by its envelope `code`,
    /// else by its HTTP status, keeping the daemon's own message; a 2xx must
    /// carry `ok`. Returns the 2xx response.
    public static func checked(_ response: LeoHTTPResponse) throws -> LeoHTTPResponse {
        guard (200..<300).contains(response.status) else { throw error(from: response) }
        try LeoDaemonEnvelope<LeoControlEmpty>.decode(response.body).expectOK()
        return response
    }

    public static func error(from response: LeoHTTPResponse) -> LeoDaemonError {
        let envelope = try? LeoDaemonEnvelope<LeoControlEmpty>.decode(response.body)
        return .daemon(
            code: envelope?.code ?? code(forStatus: response.status),
            message: envelope?.error ?? "HTTP \(response.status)",
            matches: envelope?.matches ?? []
        )
    }

    public static func code(forStatus status: Int) -> String {
        switch status {
        case 401: "unauthorized"
        case 403: "forbidden"
        case 404: "not_found"
        case 413: "too_large"
        case 429: "rate_limited"
        case 503: "unavailable"
        default: "http_\(status)"
        }
    }
}

struct LeoControlEmpty: Decodable, Sendable {}
