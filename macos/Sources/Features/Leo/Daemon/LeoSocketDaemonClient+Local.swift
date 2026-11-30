import Foundation
import LeoKit

/// This Mac's daemon endpoint: the one place that decides which socket
/// "local" means. A hosted XCTest run (B-322) gets a socket that can never
/// exist and no legacy web config, so the suite cannot reach, or post to,
/// the production daemon. A Debug build may be pointed at another daemon with
/// `LEO_SOCKET_PATH` (screenshots against an isolated demo fleet); Release
/// builds compile that out.
enum LeoLocalDaemon {
    struct Endpoint: Equatable {
        let socketPath: String
        /// Whether `~/.leo/leo.yaml` and `api.token` may be read to reach the
        /// pre-socket web API.
        let readsLegacyWebConfig: Bool
    }

    private static let productionSocketPath = NSString(string: "~/.leo/state/leo.sock").expandingTildeInPath
    /// `/dev/null` is a file, so nothing can be created or connected below it.
    private static let testHostSocketPath = "/dev/null/leo-test-host.sock"

    static let socketOverrideKey = "LEO_SOCKET_PATH"

    /// DEBUG only: the absolute socket path `LEO_SOCKET_PATH` names, else nil.
    /// A relative, tilde or empty value is ignored rather than guessed at.
    /// An override also means the app must not register or start the bundled
    /// daemon (`LeoFirstRun.isManagementEnabled`).
    static func socketOverride(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        #if DEBUG
        guard let path = environment[socketOverrideKey], path.hasPrefix("/") else { return nil }
        return path
        #else
        return nil
        #endif
    }

    /// A test host wins over an override: the suite must stay unable to reach
    /// any real daemon. An override never reads the legacy web config, since
    /// `~/.leo/leo.yaml` and `api.token` belong to the production daemon.
    static func resolve(isTestHost: Bool, environment: [String: String] = [:]) -> Endpoint {
        if isTestHost { return Endpoint(socketPath: testHostSocketPath, readsLegacyWebConfig: false) }
        if let override = socketOverride(environment: environment) { return Endpoint(socketPath: override, readsLegacyWebConfig: false) }
        return Endpoint(socketPath: productionSocketPath, readsLegacyWebConfig: true)
    }

    static let current = resolve(isTestHost: LeoSingleInstance.isRunningAsTestHost(), environment: ProcessInfo.processInfo.environment)

    static var socketPath: String { current.socketPath }

    /// The legacy web API's address and token, or nil where there is none to
    /// read (a test host).
    static func observeConfig() -> LeoObserveConfig? {
        current.readsLegacyWebConfig ? LeoObserveConfigLoader.load() : nil
    }
}

extension LeoSocketDaemonClient {
    init(socketPath: String = LeoLocalDaemon.socketPath, defaultTimeout: TimeInterval = 5, mutationTimeout: TimeInterval = 30) {
        self.init(socketPath: socketPath, defaultTimeout: defaultTimeout, mutationTimeout: mutationTimeout, transport: LeoUnixSocketTransport())
    }

    static func detectFlavor(socketPath: String = LeoLocalDaemon.socketPath) async -> LeoAPIFlavor {
        await detectFlavor(socketPath: socketPath, transport: LeoUnixSocketTransport())
    }
}

extension LeoSocketActivityClient {
    init(socketPath: String = LeoLocalDaemon.socketPath) {
        self.init(socketPath: socketPath, transport: LeoUnixSocketTransport())
    }
}
