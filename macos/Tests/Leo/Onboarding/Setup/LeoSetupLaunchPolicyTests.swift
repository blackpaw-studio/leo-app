import Foundation
import LeoKit
import Testing

@testable import Ghostty

struct LeoSetupLaunchPolicyTests {
    @Test func debugBuildsAndSocketOverridesAreDevLaunches() {
        #expect(LeoSetupLaunchPolicy.isDevLaunch(environment: [:], isDebugBuild: true))
        #expect(LeoSetupLaunchPolicy.isDevLaunch(environment: ["LEO_SOCKET_PATH": "/tmp/x.sock"], isDebugBuild: false))
        #expect(!LeoSetupLaunchPolicy.isDevLaunch(environment: [:], isDebugBuild: false))
    }

    @Test func onlyOneForcesOnboarding() {
        #expect(LeoSetupLaunchPolicy.isForced(environment: ["LEO_FORCE_ONBOARDING": "1"]))
        #expect(!LeoSetupLaunchPolicy.isForced(environment: ["LEO_FORCE_ONBOARDING": "0"]))
        #expect(!LeoSetupLaunchPolicy.isForced(environment: [:]))
    }

    @Test func aDevLaunchWithoutTheEnvVarStaysQuietButForcingShowsIt() {
        func show(forced: Bool) -> Bool {
            let env = forced ? ["LEO_FORCE_ONBOARDING": "1"] : [:]
            return LeoOnboardingTrigger.shouldShow(
                daemonLive: true, agentCount: 0, templateNames: ["assistant"], state: .pending,
                isDevLaunch: LeoSetupLaunchPolicy.isDevLaunch(environment: ["LEO_SOCKET_PATH": "/tmp/x"].merging(env) { $1 }, isDebugBuild: true),
                forced: LeoSetupLaunchPolicy.isForced(environment: env))
        }
        #expect(!show(forced: false))
        #expect(show(forced: true))
    }

    @Test func storeRoundTripsStateAndPendingValues() throws {
        let suite = "LeoSetupStoreTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let store = LeoSetupStore(defaults: defaults)
        #expect(store.state == .pending)
        store.setState(.skipped)
        #expect(store.state == .skipped)
        #expect(store.pendingValues.isEmpty)
        store.setPendingValues(["coding", "background"])
        #expect(LeoSetupStore(defaults: defaults).pendingValues == ["coding", "background"])
        store.setPendingValues([])
        #expect(store.pendingValues.isEmpty)
    }

    @Test func anUnknownStoredStateReadsAsPending() throws {
        let suite = "LeoSetupStoreTests-\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("bogus", forKey: LeoSetupStore.stateKey)
        #expect(LeoSetupStore(defaults: defaults).state == .pending)
    }
}
