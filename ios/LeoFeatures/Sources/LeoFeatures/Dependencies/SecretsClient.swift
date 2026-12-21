import ComposableArchitecture
import Foundation
import LeoKit

/// Per-daemon credentials in the Keychain.
@DependencyClient
public struct SecretsClient: Sendable {
    public var load: @Sendable (_ daemonID: String) throws -> DaemonSecrets?
    public var save: @Sendable (_ secrets: DaemonSecrets, _ daemonID: String) throws -> Void
    public var delete: @Sendable (_ daemonID: String) throws -> Void
}

public typealias KeychainError = LeoKeychainError

extension SecretsClient: DependencyKey {
    public static let testValue = SecretsClient()

    /// Generic passwords, one per daemon, readable after first unlock on
    /// this device only (so a future notification extension can read them
    /// while the phone is locked, and they never sync or back up).
    public static var liveValue: SecretsClient {
        // No data-protection flag: on iOS the default keychain is already it.
        let store = LeoKeychainStore(service: "studio.blackpaw.leo.ios.daemon", useDataProtectionKeychain: false)
        return SecretsClient(
            load: { daemonID in
                guard let data = try store.data(account: daemonID) else { return nil }
                return try JSONDecoder().decode(DaemonSecrets.self, from: data)
            },
            save: { secrets, daemonID in try store.set(try JSONEncoder().encode(secrets), account: daemonID) },
            delete: { daemonID in try store.delete(account: daemonID) }
        )
    }
}

extension DependencyValues {
    public var secrets: SecretsClient {
        get { self[SecretsClient.self] }
        set { self[SecretsClient.self] = newValue }
    }
}
