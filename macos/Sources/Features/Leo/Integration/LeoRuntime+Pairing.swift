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
    static let pairingKeychainService = "studio.blackpaw.leo.mac.daemon"

    /// This Mac's device pairing: tickets from `leo pair --json` (local CLI or
    /// one-off ssh), codes redeemed over each machine's socket (unauthenticated),
    /// the token kept in the login keychain (the data-protection keychain needs
    /// a signing entitlement this app does not have). Built once and injected.
    nonisolated static func makePairing(
        cli: LeoCLI, defaults: UserDefaults, processRunner: any LeoProcessRunning, sshExecutable: String,
        localTransport: any LeoDaemonTransport, sockets: LeoPairingSocketBook,
        secrets: any LeoSecretStoring = LeoKeychainStore(service: pairingKeychainService, useDataProtectionKeychain: false),
        computerName: String = Host.current().localizedName ?? ProcessInfo.processInfo.hostName
    ) -> LeoDevicePairingCoordinator {
        let hosts = LeoHostStore(defaults: defaults)
        let codes = LeoMachinePairCodeSource(
            local: LeoPairingService(cli: cli), processRunner: processRunner, sshExecutable: sshExecutable,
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
