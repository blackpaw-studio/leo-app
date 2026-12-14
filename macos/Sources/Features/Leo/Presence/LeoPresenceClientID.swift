import Foundation

/// The stable per-install id this Mac announces itself with.
enum LeoPresenceClientID {
    static let defaultsKey = "leo.presence.clientID"

    /// The stored id, generated and persisted on first use. A stored value that
    /// isn't a UUID is replaced.
    static func load(from defaults: UserDefaults) -> UUID {
        if let stored = defaults.string(forKey: defaultsKey), let id = UUID(uuidString: stored) { return id }
        let id = UUID()
        defaults.set(id.uuidString.lowercased(), forKey: defaultsKey)
        return id
    }
}
