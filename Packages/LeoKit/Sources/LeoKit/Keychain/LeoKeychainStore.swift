import Foundation
import Security

/// A keyed secret store (the Keychain in production, a fake in tests).
public protocol LeoSecretStoring: Sendable {
    func data(account: String) throws(LeoKeychainError) -> Data?
    func set(_ data: Data, account: String) throws(LeoKeychainError)
    func delete(account: String) throws(LeoKeychainError)
}

public struct LeoKeychainError: Error, Equatable, LocalizedError {
    public let status: OSStatus

    public init(status: OSStatus) {
        self.status = status
    }

    public var errorDescription: String? {
        let message = SecCopyErrorMessageString(status, nil) as String? ?? "status \(status)"
        return "Keychain error: \(message)"
    }
}

/// Generic-password Keychain items under one service. No access group, so
/// items are scoped to the app that wrote them.
public struct LeoKeychainStore: LeoSecretStoring {
    public let service: String
    /// `kSecAttrAccessible…` constant.
    private let accessibility: CFString
    private let useDataProtectionKeychain: Bool

    /// `useDataProtectionKeychain` is a no-op on iOS. On macOS the data
    /// protection keychain needs a signing entitlement; pass false to use
    /// the login keychain, whose per-item ACL trusts only this app.
    public init(
        service: String, accessibility: CFString = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly,
        useDataProtectionKeychain: Bool
    ) {
        self.service = service
        self.accessibility = accessibility
        self.useDataProtectionKeychain = useDataProtectionKeychain
    }

    public func data(account: String) throws(LeoKeychainError) -> Data? {
        var lookup = Self.baseQuery(service: service, account: account, useDataProtectionKeychain: useDataProtectionKeychain)
        lookup[kSecReturnData as String] = true
        lookup[kSecMatchLimit as String] = kSecMatchLimitOne
        var result: AnyObject?
        let status = SecItemCopyMatching(lookup as CFDictionary, &result)
        if status == errSecItemNotFound { return nil }
        guard status == errSecSuccess, let data = result as? Data else { throw LeoKeychainError(status: status) }
        return data
    }

    /// Updates in place, adding the item when it doesn't exist yet.
    public func set(_ data: Data, account: String) throws(LeoKeychainError) {
        let query = Self.baseQuery(service: service, account: account, useDataProtectionKeychain: useDataProtectionKeychain)
        let attributes = Self.updateAttributes(data, accessibility: accessibility)
        var status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
        if status == errSecItemNotFound {
            status = SecItemAdd(query.merging(attributes) { $1 } as CFDictionary, nil)
        }
        guard status == errSecSuccess else { throw LeoKeychainError(status: status) }
    }

    public func delete(account: String) throws(LeoKeychainError) {
        let query = Self.baseQuery(service: service, account: account, useDataProtectionKeychain: useDataProtectionKeychain)
        let status = SecItemDelete(query as CFDictionary)
        guard status == errSecSuccess || status == errSecItemNotFound else { throw LeoKeychainError(status: status) }
    }

    static func baseQuery(service: String, account: String, useDataProtectionKeychain: Bool) -> [String: Any] {
        var query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrService as String: service,
            kSecAttrAccount as String: account,
        ]
        if useDataProtectionKeychain { query[kSecUseDataProtectionKeychain as String] = true }
        return query
    }

    static func updateAttributes(_ data: Data, accessibility: CFString) -> [String: Any] {
        [kSecValueData as String: data, kSecAttrAccessible as String: accessibility]
    }
}
