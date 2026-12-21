import Foundation
import Testing

@testable import LeoKit

// MARK: Fakes

actor PairingScript {
    private(set) var tickets = 0
    private(set) var redemptions: [(ticket: LeoPairingTicket, name: String, host: LeoHostID)] = []
    private var failure: (any Error)?
    private var gate: CheckedContinuation<Void, Never>?
    private var gated = false

    func fail(with error: any Error) { failure = error }
    func holdRedemptions() { gated = true }
    func release() { gate?.resume(); gate = nil; gated = false }

    func nextTicket(daemonID: String) -> LeoPairingTicket {
        tickets += 1
        return LeoPairingTicket(daemonID: daemonID, pairingCode: "code-\(tickets)")
    }

    func redeem(_ ticket: LeoPairingTicket, name: String, host: LeoHostID) async throws -> LeoPairingGrant {
        redemptions.append((ticket, name, host))
        if gated { await withCheckedContinuation { gate = $0 } }
        if let failure { throw failure }
        return LeoPairingGrant(deviceID: "dev-\(redemptions.count)", token: "tok-\(redemptions.count)")
    }
}

struct FakeCodeSource: LeoPairCodeSource {
    let script: PairingScript
    var daemonID = "daemon-A"
    func ticket(for host: LeoHostID) async throws -> LeoPairingTicket { await script.nextTicket(daemonID: daemonID) }
}

struct FakeRedeemer: LeoPairRedeeming {
    let script: PairingScript
    func redeem(_ ticket: LeoPairingTicket, deviceName: String, host: LeoHostID) async throws -> LeoPairingGrant {
        try await script.redeem(ticket, name: deviceName, host: host)
    }
}

final class FakeSecrets: LeoSecretStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]
    var accounts: [String] { lock.withLock { items.keys.sorted() } }
    func data(account: String) throws(LeoKeychainError) -> Data? { lock.withLock { items[account] } }
    func set(_ data: Data, account: String) throws(LeoKeychainError) { lock.withLock { items[account] = data } }
    func delete(account: String) throws(LeoKeychainError) { lock.withLock { items[account] = nil } }
}

final class FakeIdentities: LeoDaemonIdentityStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var ids: [LeoHostID: String] = [:]
    func daemonID(for host: LeoHostID) -> String? { lock.withLock { ids[host] } }
    func setDaemonID(_ id: String, for host: LeoHostID) { lock.withLock { ids[host] = id } }
}

struct PairingHarness {
    let script = PairingScript()
    let secrets = FakeSecrets()
    let identities = FakeIdentities()
    let coordinator: LeoDevicePairingCoordinator

    init(daemonID: String = "daemon-A") {
        let script = script
        coordinator = LeoDevicePairingCoordinator(
            codes: FakeCodeSource(script: script, daemonID: daemonID), redeemer: FakeRedeemer(script: script),
            secrets: secrets, identities: identities, deviceName: "Leo for Mac (Test)"
        )
    }
}

extension PairingHarness {
    /// A second coordinator over the same Keychain and identity stores, as after an app restart.
    func restarted() -> LeoDevicePairingCoordinator {
        LeoDevicePairingCoordinator(
            codes: FakeCodeSource(script: script), redeemer: FakeRedeemer(script: script),
            secrets: secrets, identities: identities, deviceName: "x"
        )
    }
}

// MARK: Coordinator

struct LeoDevicePairingCoordinatorTests {
    @Test func noTokenPairsThenProvidesABearer() async throws {
        let harness = PairingHarness()
        let bearer = harness.coordinator.bearer(for: .local)
        #expect(await bearer() == nil)

        let credential = try await harness.coordinator.ensureCredential(for: .local)

        #expect(credential == LeoDeviceCredential(deviceID: "dev-1", token: "tok-1"))
        #expect(await bearer() == "tok-1")
        #expect(await harness.script.redemptions.first?.name == "Leo for Mac (Test)")
    }

    @Test func theKeychainAccountIsTheTicketsDaemonIDNotTheHostID() async throws {
        let harness = PairingHarness(daemonID: "01DAEMON")
        _ = try await harness.coordinator.ensureCredential(for: .remote("studio"))

        #expect(harness.secrets.accounts == ["01DAEMON"])
        #expect(harness.identities.daemonID(for: .remote("studio")) == "01DAEMON")
    }

    @Test func aStoredTokenIsUsedWithoutPairingAgain() async throws {
        let harness = PairingHarness()
        _ = try await harness.coordinator.ensureCredential(for: .local)
        let credential = try await harness.restarted().ensureCredential(for: .local)

        #expect(credential.token == "tok-1")
        #expect(await harness.script.tickets == 1)
    }

    @Test func twoConcurrentEnsuresRedeemOnce() async throws {
        let harness = PairingHarness()
        await harness.script.holdRedemptions()
        async let first = harness.coordinator.ensureCredential(for: .local)
        async let second = harness.coordinator.ensureCredential(for: .local)
        while await harness.script.redemptions.isEmpty { await Task.yield() }
        await harness.script.release()

        let (a, b) = try await (first, second)
        #expect(a == b)
        #expect(await harness.script.redemptions.count == 1)
    }

    @Test func forgetClearsTheBearerAndTheKeychainItemButNotTheDaemonID() async throws {
        let harness = PairingHarness()
        _ = try await harness.coordinator.ensureCredential(for: .local)

        await harness.coordinator.forget(host: .local)

        #expect(await harness.coordinator.bearer(for: .local)() == nil)
        #expect(harness.secrets.accounts.isEmpty)
        #expect(harness.identities.daemonID(for: .local) == "daemon-A")
    }

    @Test func repairReplacesTheCredential() async throws {
        let harness = PairingHarness()
        _ = try await harness.coordinator.ensureCredential(for: .local)
        let fresh = try await harness.coordinator.repair(for: .local)
        #expect(fresh.token == "tok-2")
    }

    @Test func repairIsSkippedWhenAnotherCallerAlreadyRefreshedThePastToken() async throws {
        let harness = PairingHarness()
        _ = try await harness.coordinator.ensureCredential(for: .local)
        _ = try await harness.coordinator.repair(for: .local, rejecting: "tok-1")
        let again = try await harness.coordinator.repair(for: .local, rejecting: "tok-1")

        #expect(again.token == "tok-2")
        #expect(await harness.script.redemptions.count == 2)
    }

    @Test func aFailedPairLeavesNoCredentialAndSurfacesTheError() async throws {
        let harness = PairingHarness()
        await harness.script.fail(with: LeoDevicePairingError.rateLimited)
        await #expect(throws: LeoDevicePairingError.rateLimited) { try await harness.coordinator.ensureCredential(for: .local) }
        #expect(harness.secrets.accounts.isEmpty)
        #expect(harness.identities.daemonID(for: .local) == nil)
    }

    @Test func anUnknownErrorIsWrappedAsFailed() async throws {
        let harness = PairingHarness()
        await harness.script.fail(with: LeoDaemonError.transport("boom"))
        await #expect(throws: LeoDevicePairingError.self) { try await harness.coordinator.ensureCredential(for: .local) }
    }

    @Test func pairingErrorsReadAsTheSpecSays() {
        #expect(LeoDevicePairingError.rateLimited.errorDescription == "Too many pairing attempts, try again in a minute")
        #expect(LeoDevicePairingError.devicesUnavailable.errorDescription == "This daemon has device pairing turned off (web.enabled)")
        #expect(LeoDevicePairingError.unreachable("studio is unreachable").errorDescription == "studio is unreachable")
    }
}

// MARK: Answer wrapper

struct LeoOperatorAnswerTests {
    actor Attempts {
        private(set) var count = 0
        private var unauthorizedFirst: Int
        init(unauthorizedFirst: Int) { self.unauthorizedFirst = unauthorizedFirst }
        func next() throws -> String {
            count += 1
            if unauthorizedFirst > 0 { unauthorizedFirst -= 1; throw LeoChatAnswerError.unauthorized }
            return "ok"
        }
    }

    @Test func a401RepairsOnceAndRetriesOnce() async throws {
        let harness = PairingHarness()
        let attempts = Attempts(unauthorizedFirst: 1)
        let result = try await LeoOperatorAnswer.run(host: .local, needsCredential: true, pairing: harness.coordinator) { try await attempts.next() }

        #expect(result == "ok")
        #expect(await attempts.count == 2)
        #expect(await harness.script.redemptions.count == 2)
    }

    @Test func aSecond401IsThrownAfterExactlyTwoPairings() async throws {
        let harness = PairingHarness()
        let attempts = Attempts(unauthorizedFirst: 5)
        await #expect(throws: LeoChatAnswerError.unauthorized) {
            try await LeoOperatorAnswer.run(host: .local, needsCredential: true, pairing: harness.coordinator) { try await attempts.next() }
        }
        #expect(await attempts.count == 2)
        #expect(await harness.script.redemptions.count == 2)
    }

    @Test func anOrdinaryAnswerWithNoTokenIsSentWithoutPairing() async throws {
        let harness = PairingHarness()
        let attempts = Attempts(unauthorizedFirst: 0)
        _ = try await LeoOperatorAnswer.run(host: .local, needsCredential: false, pairing: harness.coordinator) { try await attempts.next() }
        #expect(await harness.script.tickets == 0)
    }

    @Test func anOrdinaryAnswerThatGets401IsNotRepaired() async throws {
        let harness = PairingHarness()
        let attempts = Attempts(unauthorizedFirst: 1)
        await #expect(throws: LeoChatAnswerError.unauthorized) {
            try await LeoOperatorAnswer.run(host: .local, needsCredential: false, pairing: harness.coordinator) { try await attempts.next() }
        }
        #expect(await harness.script.tickets == 0)
    }

    @Test func aPairFailureBeforeTheAnswerStopsTheRequest() async throws {
        let harness = PairingHarness()
        await harness.script.fail(with: LeoDevicePairingError.devicesUnavailable)
        let attempts = Attempts(unauthorizedFirst: 0)
        await #expect(throws: LeoDevicePairingError.devicesUnavailable) {
            try await LeoOperatorAnswer.run(host: .local, needsCredential: true, pairing: harness.coordinator) { try await attempts.next() }
        }
        #expect(await attempts.count == 0)
    }
}

// MARK: Redeemer

struct LeoSocketPairRedeemerTests {
    actor RecordingTransport: LeoChatTransport {
        let status: Int
        let body: String
        private(set) var requests: [LeoHTTPRequest] = []
        init(status: Int, body: String = "{}") { self.status = status; self.body = body }
        func send(_ request: LeoHTTPRequest, timeout _: TimeInterval) async throws -> LeoHTTPResponse {
            requests.append(request)
            return LeoHTTPResponse(status: status, body: Data(body.utf8))
        }
    }

    static let ticket = LeoPairingTicket(daemonID: "d", pairingCode: "ABC-123")

    @Test(arguments: [(401, LeoDevicePairingError.codeRejected), (429, .rateLimited), (503, .devicesUnavailable), (400, .invalidName)])
    func mapsTheDaemonsRefusals(_ status: Int, _ expected: LeoDevicePairingError) async {
        let transport = RecordingTransport(status: status, body: #"{"ok":false,"error":"nope"}"#)
        let redeemer = LeoSocketPairRedeemer { _ in transport }
        await #expect(throws: expected) { try await redeemer.redeem(Self.ticket, deviceName: "n", host: .local) }
    }

    @Test func theBodyCarriesTheCodeAndTheDeviceNameAndNoAuthorization() async throws {
        let transport = RecordingTransport(status: 200, body: #"{"ok":true,"data":{"device_id":"dev","token":"tok"}}"#)
        let grant = try await LeoSocketPairRedeemer { _ in transport }.redeem(Self.ticket, deviceName: "Leo for Mac (Test)", host: .local)

        #expect(grant == LeoPairingGrant(deviceID: "dev", token: "tok"))
        let request = try #require(await transport.requests.first)
        #expect(request.method == "POST")
        #expect(request.path == "/api/v1/pair")
        #expect(request.headers["Authorization"] == nil)
        let body = try #require(request.body.flatMap { try JSONSerialization.jsonObject(with: $0) as? [String: String] })
        #expect(body == ["pairing_code": "ABC-123", "device_name": "Leo for Mac (Test)"])
    }

    @Test func aHostWithNoTransportIsUnreachable() async {
        let redeemer = LeoSocketPairRedeemer { _ in nil }
        await #expect(throws: LeoDevicePairingError.unreachable("studio is unreachable")) {
            try await redeemer.redeem(Self.ticket, deviceName: "n", host: .remote("studio"))
        }
    }

    @Test func anUnreadableSuccessBodyIsAFailure() async {
        let redeemer = LeoSocketPairRedeemer { _ in RecordingTransport(status: 200, body: "<html>") }
        await #expect(throws: LeoDevicePairingError.self) { try await redeemer.redeem(Self.ticket, deviceName: "n", host: .local) }
    }
}

// MARK: Device name

struct LeoDeviceNameTests {
    @Test func prefixesTheComputerName() {
        #expect(LeoDeviceName.mac(computerName: "Evan's MacBook Pro") == "Leo for Mac (Evan's MacBook Pro)")
    }

    @Test func aLongNameIsTruncatedToTheDaemonsSixtyFourRunes() {
        let name = LeoDeviceName.mac(computerName: String(repeating: "é", count: 200))
        #expect(name.unicodeScalars.count <= LeoDeviceName.maximumRunes)
        #expect(name.hasPrefix("Leo for Mac (é") && name.hasSuffix("é)"))
    }

    @Test func controlAndFormatCharactersAreStripped() {
        let name = LeoDeviceName.mac(computerName: "A\u{0}B\nC\u{202E}D\u{200B}E\tF")
        #expect(name == "Leo for Mac (A B C D E F)")
        #expect(!name.unicodeScalars.contains { $0.properties.generalCategory == .control || $0.properties.generalCategory == .format })
    }

    @Test(arguments: ["", "   ", "\n\u{0}"]) func anEmptyNameFallsBackToTheBareLabel(_ name: String) {
        #expect(LeoDeviceName.mac(computerName: name) == "Leo for Mac")
    }
}
