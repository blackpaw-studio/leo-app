import Foundation
import LeoKit

/// Whether this process is a development launch, and whether setup is forced.
enum LeoSetupLaunchPolicy {
    static let forceKey = "LEO_FORCE_ONBOARDING"

    /// DEBUG builds and `LEO_SOCKET_PATH` demo runs: setup stays quiet unless forced.
    static func isDevLaunch(
        environment: [String: String] = ProcessInfo.processInfo.environment, isDebugBuild: Bool = Self.isDebugBuild
    ) -> Bool {
        isDebugBuild || environment[LeoLocalDaemon.socketOverrideKey] != nil
    }

    static func isForced(environment: [String: String] = ProcessInfo.processInfo.environment) -> Bool {
        environment[forceKey] == "1"
    }

    static var isDebugBuild: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }
}

/// What setup remembers between launches: whether it was finished or skipped,
/// and the templates a run created whose values write still has to happen.
struct LeoSetupStore: Sendable {
    static let stateKey = "LeoSetup.state"
    static let pendingKey = "LeoSetup.pendingValues"

    let defaults: UserDefaults

    var state: LeoOnboardingState {
        defaults.string(forKey: Self.stateKey).flatMap(LeoOnboardingState.init(rawValue:)) ?? .pending
    }

    func setState(_ state: LeoOnboardingState) {
        if state == .pending { defaults.removeObject(forKey: Self.stateKey) } else { defaults.set(state.rawValue, forKey: Self.stateKey) }
    }

    var pendingValues: Set<String> { Set(defaults.stringArray(forKey: Self.pendingKey) ?? []) }

    func setPendingValues(_ names: Set<String>) {
        if names.isEmpty { defaults.removeObject(forKey: Self.pendingKey) } else { defaults.set(names.sorted(), forKey: Self.pendingKey) }
    }
}
