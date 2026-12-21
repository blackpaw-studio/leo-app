import Foundation
import LeoKit

/// Each machine's daemon id (from its `leo pair` output), which keys that
/// machine's Keychain token. A map of its own in defaults, beside `leo.hosts`
/// and not a field of `LeoHostConfiguration`: that struct is `Hashable`, so a
/// new field would change a machine's configuration equality the moment pairing
/// recorded an id, and it has no home for This Mac.
struct LeoDaemonIdentityStore: LeoDaemonIdentityStoring, @unchecked Sendable {
    static let key = "leo.hosts.daemonIDs"
    /// The connection each token was paired over (`LeoPairingConnection`).
    static let connectionsKey = "leo.hosts.daemonConnections"

    // UserDefaults is thread-safe; it just isn't annotated Sendable.
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func daemonID(for host: LeoHostID) -> String? {
        stored(Self.key)[Self.entryKey(host)]
    }

    func setDaemonID(_ id: String, for host: LeoHostID) {
        write(id, forEntry: Self.entryKey(host), in: Self.key)
    }

    func connection(for host: LeoHostID) -> String? {
        stored(Self.connectionsKey)[Self.entryKey(host)]
    }

    func setConnection(_ connection: String, for host: LeoHostID) {
        write(connection, forEntry: Self.entryKey(host), in: Self.connectionsKey)
    }

    /// Drops the machine's id and connection; the Keychain item is the
    /// pairing coordinator's to delete (`forget`).
    func remove(_ host: LeoHostID) {
        for key in [Self.key, Self.connectionsKey] {
            var entries = stored(key)
            guard entries.removeValue(forKey: Self.entryKey(host)) != nil else { continue }
            defaults.set(entries, forKey: key)
        }
    }

    private func write(_ value: String, forEntry entry: String, in key: String) {
        var entries = stored(key)
        entries[entry] = value
        defaults.set(entries, forKey: key)
    }

    private func stored(_ key: String) -> [String: String] {
        defaults.dictionary(forKey: key) as? [String: String] ?? [:]
    }

    /// Machine names are unique ignoring case (`LeoHostStore.save`).
    private static func entryKey(_ host: LeoHostID) -> String {
        switch host {
        case .local: "local"
        case .remote(let name): "remote:\(name.lowercased())"
        }
    }
}
