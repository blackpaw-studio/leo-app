import Foundation
import LeoKit

/// The forwarded socket each connected machine answers on, for redeeming a
/// pairing code on a machine that is up. Written as machines connect and
/// drop, read from the pairing coordinator's off-main redeemer.
final class LeoPairingSocketBook: @unchecked Sendable {
    private let lock = NSLock()
    private var paths: [LeoHostID: String] = [:]

    func set(_ path: String, for host: LeoHostID) {
        lock.withLock { paths[host] = path }
    }

    func clear(_ host: LeoHostID) {
        lock.withLock { paths[host] = nil }
    }

    func path(for host: LeoHostID) -> String? {
        lock.withLock { paths[host] }
    }
}

extension LeoRuntime {
    nonisolated static let pairingKeychainService = "studio.blackpaw.leo.mac.daemon"

    nonisolated static let pairingKeychainServiceKey = "LEO_PAIRING_KEYCHAIN_SERVICE"

    /// The Keychain service holding the device token. A DEBUG build takes
    /// `LEO_PAIRING_KEYCHAIN_SERVICE` when set, so a test run never touches
    /// the item the released app keeps under the shared name.
    nonisolated static func pairingService(environment: [String: String]) -> String {
        #if DEBUG
        if let name = environment[pairingKeychainServiceKey], !name.isEmpty { return name }
        #endif
        return pairingKeychainService
    }

    /// This Mac's device pairing: tickets from `leo pair --json` (local CLI or
    /// one-off ssh), codes redeemed over each machine's socket (unauthenticated),
    /// the token kept in the login keychain (the data-protection keychain needs
    /// a signing entitlement this app does not have). Built once and injected.
    nonisolated static func makePairing(
        cli: LeoCLI, defaults: UserDefaults, processRunner: any LeoProcessRunning, sshExecutable: String,
        localTransport: any LeoDaemonTransport, sockets: LeoPairingSocketBook,
        secrets: any LeoSecretStoring = LeoKeychainStore(
            service: pairingService(environment: ProcessInfo.processInfo.environment), useDataProtectionKeychain: false
        ),
        computerName: String = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
    ) -> LeoDevicePairingCoordinator {
        let hosts = LeoHostStore(defaults: defaults)
        let codes = LeoMachinePairCodeSource(
            // An explicit executable setting wins here as it does for the iPhone pairing panel:
            // a code minted by another `leo` belongs to another daemon, which rejects it.
            local: LeoPairingService(cli: cli.overriding(executable: defaults.string(forKey: "leo.executablePath"))),
            processRunner: processRunner, sshExecutable: sshExecutable,
            configuration: { host in
                guard case .remote(let name) = host else { return nil }
                return hosts.load().first { $0.name == name }
            }
        )
        let redeemer = LeoSocketPairRedeemer { host in
            if host == .local {
                return LeoSocketChatTransport(socketPath: LeoLocalDaemon.socketPath, transport: localTransport)
            }
            guard let path = sockets.path(for: host) else { return nil }
            return LeoSocketChatTransport(socketPath: path, transport: LeoTunnelSocketTransport(base: LeoUnixSocketTransport()))
        }
        return LeoDevicePairingCoordinator(
            codes: codes, redeemer: redeemer, secrets: secrets, identities: LeoDaemonIdentityStore(defaults: defaults),
            deviceName: LeoDeviceName.mac(computerName: computerName)
        )
    }
}
