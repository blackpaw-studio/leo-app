import Foundation

public enum LeoPresenceError: Error, Equatable, Sendable {
    /// The daemon predates the presence routes.
    case unsupported
}

/// `PUT /api/v1/presence` and `DELETE /api/v1/presence/{client_id}`.
enum LeoPresenceWire {
    static let root = "/api/v1/presence"

    static func path(for clientID: UUID) -> String { "\(root)/\(clientID.uuidString.lowercased())" }

    static func putBody(clientID: UUID, ttl: TimeInterval) throws -> Data {
        struct Body: Encodable {
            let clientID: String
            let platform: String
            let ttlSeconds: Int
            enum CodingKeys: String, CodingKey {
                case clientID = "client_id"
                case platform
                case ttlSeconds = "ttl_s"
            }
        }
        return try JSONEncoder().encode(Body(clientID: clientID.uuidString.lowercased(), platform: "mac", ttlSeconds: Int(ttl)))
    }
}
