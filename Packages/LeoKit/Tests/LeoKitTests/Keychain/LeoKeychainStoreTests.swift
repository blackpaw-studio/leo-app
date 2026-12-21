import Foundation
import Security
import Testing

@testable import LeoKit

struct LeoKeychainStoreTests {
    @Test func baseQueryCarriesServiceAccountAndTheDataProtectionFlagAsGiven() {
        let query = LeoKeychainStore.baseQuery(service: "svc", account: "acct", useDataProtectionKeychain: true)

        #expect(query[kSecClass as String] as? String == kSecClassGenericPassword as String)
        #expect(query[kSecAttrService as String] as? String == "svc")
        #expect(query[kSecAttrAccount as String] as? String == "acct")
        #expect(query[kSecUseDataProtectionKeychain as String] as? Bool == true)
    }

    @Test func baseQueryNeverSetsAnAccessGroup() {
        for flag in [true, false] {
            let query = LeoKeychainStore.baseQuery(service: "svc", account: "acct", useDataProtectionKeychain: flag)
            #expect(query[kSecAttrAccessGroup as String] == nil)
        }
    }

    @Test func legacyKeychainQueryOmitsTheDataProtectionKey() {
        let query = LeoKeychainStore.baseQuery(service: "svc", account: "acct", useDataProtectionKeychain: false)
        #expect(query[kSecUseDataProtectionKeychain as String] == nil)
    }

    @Test func iOSParametersReproduceTodaysQueryFieldForField() {
        let query = LeoKeychainStore.baseQuery(service: "studio.blackpaw.leo.ios.daemon", account: "daemon-1", useDataProtectionKeychain: false)
        let expected: [String: String] = [
            kSecClass as String: kSecClassGenericPassword as String,
            kSecAttrService as String: "studio.blackpaw.leo.ios.daemon",
            kSecAttrAccount as String: "daemon-1",
        ]
        #expect(Set(query.keys) == Set(expected.keys))
        for (key, value) in expected { #expect(query[key] as? String == value) }
    }

    @Test func updateAttributesCarryTheValueAndTheAccessibility() {
        let attributes = LeoKeychainStore.updateAttributes(Data("v".utf8), accessibility: kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly)
        #expect(attributes[kSecValueData as String] as? Data == Data("v".utf8))
        #expect(attributes[kSecAttrAccessible as String] as? String == kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly as String)
    }

    @Test func errorDescriptionNamesTheStatus() {
        #expect(LeoKeychainError(status: errSecMissingEntitlement).errorDescription?.hasPrefix("Keychain error") == true)
    }
}
