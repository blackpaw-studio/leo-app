import Testing

@testable import Ghostty

struct LeoPairingKeychainServiceTests {
    @Test func aDebugBuildKeepsItsTokenUnderTheServiceTheEnvironmentNames() {
        let environment = ["LEO_PAIRING_KEYCHAIN_SERVICE": "studio.blackpaw.leo.test-only"]
        #expect(LeoRuntime.pairingService(environment: environment) == "studio.blackpaw.leo.test-only")
    }

    @Test(arguments: [[:], ["LEO_PAIRING_KEYCHAIN_SERVICE": ""]])
    func withoutANameItIsTheAppsOwnService(environment: [String: String]) {
        #expect(LeoRuntime.pairingService(environment: environment) == LeoRuntime.pairingKeychainService)
    }
}
