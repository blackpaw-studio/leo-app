import Foundation
import LeoKit

/// Mints a pairing ticket on a machine with `leo pair --json`: through the
/// local `LeoCLI` for This Mac, or a one-off `ssh … leo pair --json` for a
/// remote machine (the same transport the remote template list uses).
struct LeoMachinePairCodeSource: LeoPairCodeSource {
    static let timeout: TimeInterval = LeoPairingService.timeout
    /// ssh's own exit status for a connection failure.
    static let sshConnectionFailure: Int32 = 255

    let local: LeoPairingService
    let processRunner: any LeoProcessRunning
    let sshExecutable: String
    let configuration: @Sendable (LeoHostID) -> LeoHostConfiguration?

    func ticket(for host: LeoHostID) async throws -> LeoPairingTicket {
        let payload: LeoPairingPayload
        do {
            payload = try await pairPayload(for: host)
        } catch let error as LeoPairingError {
            throw Self.map(error, host: host)
        } catch let error as LeoDevicePairingError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw LeoDevicePairingError.unreachable("\(host.displayName) is unreachable")
        }
        guard payload.expiresAt > Date() else { throw Self.map(.expired, host: host) }
        return LeoPairingTicket(daemonID: payload.daemonID, pairingCode: payload.pairingCode)
    }

    private func pairPayload(for host: LeoHostID) async throws -> LeoPairingPayload {
        guard case .remote = host else { return try await local.pair() }
        guard let configuration = configuration(host) else {
            throw LeoDevicePairingError.unreachable("\(host.displayName) is not configured")
        }
        let arguments = try LeoSSHCommand(configuration: configuration)
            .execArguments(remoteCommand: [configuration.remoteLeoPath, "pair", "--json"])
        let result = try await processRunner.run(executable: sshExecutable, arguments: arguments, timeout: Self.timeout)
        if result.status == Self.sshConnectionFailure {
            throw LeoDevicePairingError.unreachable("\(host.displayName) is unreachable")
        }
        return try LeoPairingService.pairPayload(from: result)
    }

    static func map(_ error: LeoPairingError, host: LeoHostID) -> LeoDevicePairingError {
        switch error {
        case .webDisabled: .devicesUnavailable
        case .unavailable: .unreachable("\(host.displayName) is unreachable")
        case .expired, .leo, .unreadable: .failed(error.message)
        }
    }
}
