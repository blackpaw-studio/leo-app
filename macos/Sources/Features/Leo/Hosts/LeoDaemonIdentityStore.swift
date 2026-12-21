import Foundation
import LeoKit

/// Each machine's daemon id (from its `leo pair` output), which keys that
/// machine's Keychain token. A map of its own in defaults, beside `leo.hosts`
/// and not a field of `LeoHostConfiguration`: that struct is `Hashable`, so a
/// new field would change a machine's configuration equality the moment pairing
/// recorded an id, and it has no home for This Mac.
struct LeoDaemonIdentityStore: LeoDaemonIdentityStoring, @unchecked Sendable {
    static let key = "leo.hosts.daemonIDs"

    // UserDefaults is thread-safe; it just isn't annotated Sendable.
    private let defaults: UserDefaults

    init(defaults: UserDefaults) {
        self.defaults = defaults
    }

    func daemonID(for host: LeoHostID) -> String? {
        stored()[Self.entryKey(host)]
    }

    func setDaemonID(_ id: String, for host: LeoHostID) {
        var entries = stored()
        entries[Self.entryKey(host)] = id
        defaults.set(entries, forKey: Self.key)
    }

    /// Drops the machine's entry; the Keychain item is the pairing
    /// coordinator's to delete (`forget`).
    func remove(_ host: LeoHostID) {
        var entries = stored()
        guard entries.removeValue(forKey: Self.entryKey(host)) != nil else { return }
        defaults.set(entries, forKey: Self.key)
    }

    private func stored() -> [String: String] {
        defaults.dictionary(forKey: Self.key) as? [String: String] ?? [:]
    }

    /// Machine names are unique ignoring case (`LeoHostStore.save`).
    private static func entryKey(_ host: LeoHostID) -> String {
        switch host {
        case .local: "local"
        case .remote(let name): "remote:\(name.lowercased())"
        }
    }
}
