import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

@MainActor @Suite(.timeLimit(.minutes(1)))
struct LeoApprovalsSettingsModelTests {
    private actor Script {
        private(set) var pairings = 0
        private var failure: (any Error)?
        func fail(with error: (any Error)?) { failure = error }
        func pair() throws -> LeoPairingGrant {
            pairings += 1
            if let failure { throw failure }
            return LeoPairingGrant(deviceID: "dev-\(pairings)", token: "tok-\(pairings)")
        }
    }

    private struct Codes: LeoPairCodeSource {
        func ticket(for host: LeoHostID) async throws -> LeoPairingTicket { LeoPairingTicket(daemonID: "d", pairingCode: "c") }
    }

    private struct Redeemer: LeoPairRedeeming {
        let script: Script
        func redeem(_ ticket: LeoPairingTicket, deviceName: String, host: LeoHostID) async throws -> LeoPairingGrant { try await script.pair() }
    }

    private final class Secrets: LeoSecretStoring, @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String: Data] = [:]
        func data(account: String) throws(LeoKeychainError) -> Data? { lock.withLock { items[account] } }
        func set(_ data: Data, account: String) throws(LeoKeychainError) { lock.withLock { items[account] = data } }
        func delete(account: String) throws(LeoKeychainError) { lock.withLock { items[account] = nil } }
    }

    private let script = Script()

    private func make(paired: Bool) async throws -> LeoApprovalsSettingsModel {
        let pairing = LeoDevicePairingCoordinator(
            codes: Codes(), redeemer: Redeemer(script: script), secrets: Secrets(),
            identities: LeoDaemonIdentityStore(defaults: LeoInMemoryDefaults()), deviceName: "n"
        )
        await pairing.bind(.local, to: "test-connection")
        if paired { _ = try await pairing.ensureCredential(for: .local) }
        let model = LeoApprovalsSettingsModel(host: .local, pairing: pairing)
        await model.load()
        return model
    }

    @Test func showsPairedWithTheDeviceID() async throws {
        let model = try await make(paired: true)
        #expect(model.statusText == "Approvals: Paired · dev-1")
        #expect(model.isPaired)
    }

    @Test func showsNotPairedWithoutAToken() async throws {
        let model = try await make(paired: false)
        #expect(model.statusText == "Approvals: Not paired")
        #expect(!model.isPaired)
    }

    @Test func repairingReplacesTheDeviceID() async throws {
        let model = try await make(paired: true)
        await model.repair()
        #expect(model.statusText == "Approvals: Paired · dev-2")
        #expect(model.error == nil)
        #expect(!model.isWorking)
    }

    @Test func repairingFromNotPairedPairs() async throws {
        let model = try await make(paired: false)
        await model.repair()
        #expect(model.isPaired)
    }

    @Test func aFailedRepairShowsTheDaemonsReason() async throws {
        let model = try await make(paired: false)
        await script.fail(with: LeoDevicePairingError.devicesUnavailable)
        await model.repair()
        #expect(model.error == "This daemon has device pairing turned off (web.enabled)")
        #expect(model.statusText == "Approvals: Not paired")
        #expect(!model.isWorking)
    }

    @Test func forgettingLeadsToNotPaired() async throws {
        let model = try await make(paired: true)
        await model.forget()
        #expect(model.statusText == "Approvals: Not paired")
        let reloaded = LeoApprovalsSettingsModel(host: .local, pairing: LeoDevicePairingCoordinator(
            codes: Codes(), redeemer: Redeemer(script: script), secrets: Secrets(),
            identities: LeoDaemonIdentityStore(defaults: LeoInMemoryDefaults()), deviceName: "n"
        ))
        await reloaded.load()
        #expect(!reloaded.isPaired)
    }
}
