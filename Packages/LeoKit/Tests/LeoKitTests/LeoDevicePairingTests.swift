import Foundation
import Testing

@testable import LeoKit

// MARK: Fakes

actor PairingScript {
    private(set) var tickets = 0
    private(set) var redemptions: [(ticket: LeoPairingTicket, name: String, host: LeoHostID)] = []
    private var failure: (any Error)?
    private var gates: [CheckedContinuation<Void, Never>] = []
    private var gated = false

    func fail(with error: any Error) { failure = error }
    func holdRedemptions() { gated = true }
    func release() { gates.forEach { $0.resume() }; gates = []; gated = false }

    func nextTicket(daemonID: String) -> LeoPairingTicket {
        tickets += 1
        return LeoPairingTicket(daemonID: daemonID, pairingCode: "code-\(tickets)")
    }

    func redeem(_ ticket: LeoPairingTicket, name: String, host: LeoHostID) async throws -> LeoPairingGrant {
        redemptions.append((ticket, name, host))
        let number = redemptions.count
        if gated { await withCheckedContinuation { gates.append($0) } }
        if let failure { throw failure }
        return LeoPairingGrant(deviceID: "dev-\(number)", token: "tok-\(number)")
    }
}

struct FakeCodeSource: LeoPairCodeSource {
    let script: PairingScript
    var daemonID = "daemon-A"
    func ticket(for host: LeoHostID) async throws -> LeoPairingTicket { await script.nextTicket(daemonID: daemonID) }
}

actor GatedCodeSource: LeoPairCodeSource {
    let script: PairingScript
    private var gate: CheckedContinuation<Void, Never>?
    private(set) var isWaiting = false
    init(script: PairingScript) { self.script = script }
    func release() { gate?.resume(); gate = nil }
    func ticket(for host: LeoHostID) async throws -> LeoPairingTicket {
        let ticket = await script.nextTicket(daemonID: "daemon-A")
        isWaiting = true
        await withCheckedContinuation { gate = $0 }
        isWaiting = false
        return ticket
    }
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
    private var connections: [LeoHostID: String] = [:]
    func daemonID(for host: LeoHostID) -> String? { lock.withLock { ids[host] } }
    func setDaemonID(_ id: String, for host: LeoHostID) { lock.withLock { ids[host] = id } }
    func connection(for host: LeoHostID) -> String? { lock.withLock { connections[host] } }
    func setConnection(_ connection: String, for host: LeoHostID) { lock.withLock { connections[host] = connection } }
    func remove(_ host: LeoHostID) { lock.withLock { ids[host] = nil; connections[host] = nil } }
}

struct PairingHarness {
    let script = PairingScript()
    let secrets = FakeSecrets()
    let identities = FakeIdentities()
    let coordinator: LeoDevicePairingCoordinator

    static let connection = "conn-1"
    static let hosts: [LeoHostID] = [.local, .remote("studio")]

    init(daemonID: String = "daemon-A") {
        let script = script
        coordinator = LeoDevicePairingCoordinator(
            codes: FakeCodeSource(script: script, daemonID: daemonID), redeemer: FakeRedeemer(script: script),
            secrets: secrets, identities: identities, deviceName: "Leo for Mac (Test)"
        )
    }

    /// A harness whose hosts are connected, as in the app once a machine is up.
    static func ready(daemonID: String = "daemon-A") async -> PairingHarness {
        let harness = PairingHarness(daemonID: daemonID)
        for host in hosts { await harness.coordinator.bind(host, to: connection) }
        return harness
    }
}

extension PairingHarness {
    /// A second coordinator over the same Keychain and identity stores, as after an app restart.
    func restarted() async -> LeoDevicePairingCoordinator {
        let coordinator = LeoDevicePairingCoordinator(
            codes: FakeCodeSource(script: script), redeemer: FakeRedeemer(script: script),
            secrets: secrets, identities: identities, deviceName: "x"
        )
        for host in Self.hosts { await coordinator.bind(host, to: Self.connection) }
        return coordinator
    }
}

// MARK: Coordinator

struct LeoDevicePairingCoordinatorTests {
    @Test func noTokenPairsThenProvidesABearer() async throws {
        let harness = await PairingHarness.ready()
        let bearer = harness.coordinator.bearer(for: .local)
        #expect(await bearer() == nil)

        let credential = try await harness.coordinator.ensureCredential(for: .local)

        #expect(credential == LeoDeviceCredential(deviceID: "dev-1", token: "tok-1"))
        #expect(await bearer() == "tok-1")
        #expect(await harness.script.redemptions.first?.name == "Leo for Mac (Test)")
    }

    @Test func theKeychainAccountIsTheTicketsDaemonIDNotTheHostID() async throws {
        let harness = await PairingHarness.ready(daemonID: "01DAEMON")
        _ = try await harness.coordinator.ensureCredential(for: .remote("studio"))

        #expect(harness.secrets.accounts == ["01DAEMON"])
        #expect(harness.identities.daemonID(for: .remote("studio")) == "01DAEMON")
    }

    @Test func aStoredTokenIsUsedWithoutPairingAgain() async throws {
        let harness = await PairingHarness.ready()
        _ = try await harness.coordinator.ensureCredential(for: .local)
        let credential = try await harness.restarted().ensureCredential(for: .local)

        #expect(credential.token == "tok-1")
        #expect(await harness.script.tickets == 1)
    }

    @Test func twoConcurrentEnsuresRedeemOnce() async throws {
        let harness = await PairingHarness.ready()
        await harness.script.holdRedemptions()
        async let first = harness.coordinator.ensureCredential(for: .local)
        async let second = harness.coordinator.ensureCredential(for: .local)
        while await harness.script.redemptions.isEmpty { await Task.yield() }
        await harness.script.release()

        let (a, b) = try await (first, second)
        #expect(a == b)
        #expect(await harness.script.redemptions.count == 1)
    }

    @Test func forgetClearsTheBearerTheKeychainItemAndTheDaemonID() async throws {
        let harness = await PairingHarness.ready()
        _ = try await harness.coordinator.ensureCredential(for: .local)

        await harness.coordinator.forget(host: .local)

        #expect(await harness.coordinator.bearer(for: .local)() == nil)
        #expect(harness.secrets.accounts.isEmpty)
        #expect(harness.identities.daemonID(for: .local) == nil)
    }

    @Test func repairReplacesTheCredential() async throws {
        let harness = await PairingHarness.ready()
        _ = try await harness.coordinator.ensureCredential(for: .local)
        let fresh = try await harness.coordinator.repair(for: .local)
        #expect(fresh.token == "tok-2")
    }

    @Test func repairIsSkippedWhenAnotherCallerAlreadyRefreshedThePastToken() async throws {
        let harness = await PairingHarness.ready()
        _ = try await harness.coordinator.ensureCredential(for: .local)
        _ = try await harness.coordinator.repair(for: .local, rejecting: "tok-1")
        let again = try await harness.coordinator.repair(for: .local, rejecting: "tok-1")

        #expect(again.token == "tok-2")
        #expect(await harness.script.redemptions.count == 2)
    }

    @Test func aFailedPairLeavesNoCredentialAndSurfacesTheError() async throws {
        let harness = await PairingHarness.ready()
        await harness.script.fail(with: LeoDevicePairingError.rateLimited)
        await #expect(throws: LeoDevicePairingError.rateLimited) { try await harness.coordinator.ensureCredential(for: .local) }
        #expect(harness.secrets.accounts.isEmpty)
        #expect(harness.identities.daemonID(for: .local) == nil)
    }

    @Test func anUnknownErrorIsWrappedAsFailed() async throws {
        let harness = await PairingHarness.ready()
        await harness.script.fail(with: LeoDaemonError.transport("boom"))
        await #expect(throws: LeoDevicePairingError.self) { try await harness.coordinator.ensureCredential(for: .local) }
    }

    // MARK: Connection binding

    @Test func noBearerIsOfferedUntilTheHostIsConnected() async throws {
        // A token paired earlier is in the Keychain, but nothing has connected yet.
        let earlier = await PairingHarness.ready()
        _ = try await earlier.coordinator.ensureCredential(for: .remote("studio"))
        let fresh = LeoDevicePairingCoordinator(
            codes: FakeCodeSource(script: earlier.script), redeemer: FakeRedeemer(script: earlier.script),
            secrets: earlier.secrets, identities: earlier.identities, deviceName: "x"
        )

        #expect(await fresh.bearer(for: .remote("studio"))() == nil)
        #expect(await fresh.credential(for: .remote("studio")) == nil)
        await #expect(throws: LeoDevicePairingError.self) { try await fresh.ensureCredential(for: .remote("studio")) }
        #expect(await earlier.script.tickets == 1, "an unconnected host must not pair")
    }

    @Test func droppingTheConnectionWithdrawsTheBearerAndReconnectingTheSameOneRestoresIt() async throws {
        let harness = await PairingHarness.ready()
        _ = try await harness.coordinator.ensureCredential(for: .remote("studio"))

        harness.coordinator.unbind(.remote("studio"))
        #expect(await harness.coordinator.bearer(for: .remote("studio"))() == nil)

        await harness.coordinator.bind(.remote("studio"), to: PairingHarness.connection)
        #expect(await harness.coordinator.bearer(for: .remote("studio"))() == "tok-1")
    }

    @Test func aChangedConnectionDropsTheTokenTheCacheAndTheIdentity() async throws {
        let harness = await PairingHarness.ready()
        let studio = LeoHostID.remote("studio")
        _ = try await harness.coordinator.ensureCredential(for: studio)
        let bearer = harness.coordinator.bearer(for: studio)
        #expect(await bearer() == "tok-1")

        harness.coordinator.unbind(studio)
        await harness.coordinator.bind(studio, to: "conn-2")

        #expect(await bearer() == nil, "the old daemon's token must never reach the new connection")
        #expect(harness.secrets.accounts.isEmpty)
        #expect(harness.identities.daemonID(for: studio) == nil)
        #expect(harness.identities.connection(for: studio) == "conn-2")
    }

    @Test func aStoredTokenWithNoRecordedConnectionIsDroppedOnFirstConnect() async throws {
        let harness = PairingHarness()
        try harness.secrets.set(JSONEncoder().encode(LeoDeviceCredential(deviceID: "old", token: "stale")), account: "daemon-X")
        harness.identities.setDaemonID("daemon-X", for: .remote("studio"))

        await harness.coordinator.bind(.remote("studio"), to: "conn-1")

        #expect(await harness.coordinator.bearer(for: .remote("studio"))() == nil)
        #expect(harness.secrets.accounts.isEmpty)
    }

    @Test func aPairingRecordsTheConnectionItWasMadeOver() async throws {
        let harness = await PairingHarness.ready()
        _ = try await harness.coordinator.ensureCredential(for: .remote("studio"))
        #expect(harness.identities.connection(for: .remote("studio")) == PairingHarness.connection)
    }

    // MARK: Pending pairings

    @Test func forgettingWhilePairingLeavesNothingBehind() async throws {
        let harness = await PairingHarness.ready()
        await harness.script.holdRedemptions()
        let pending = Task { try await harness.coordinator.ensureCredential(for: .local) }
        while await harness.script.redemptions.isEmpty { await Task.yield() }

        await harness.coordinator.forget(host: .local)
        await harness.script.release()

        await #expect(throws: LeoDevicePairingError.self) { try await pending.value }
        #expect(harness.secrets.accounts.isEmpty)
        #expect(harness.identities.daemonID(for: .local) == nil)
        #expect(await harness.coordinator.bearer(for: .local)() == nil)
    }

    @Test func aConnectionDroppingWhilePairingDiscardsTheResult() async throws {
        let harness = await PairingHarness.ready()
        await harness.script.holdRedemptions()
        let pending = Task { try await harness.coordinator.ensureCredential(for: .remote("studio")) }
        while await harness.script.redemptions.isEmpty { await Task.yield() }

        harness.coordinator.unbind(.remote("studio"))
        await harness.script.release()

        await #expect(throws: LeoDevicePairingError.self) { try await pending.value }
        #expect(harness.secrets.accounts.isEmpty)
        #expect(harness.identities.daemonID(for: .remote("studio")) == nil)
    }

    @Test func aStalePairingIsNotRedeemedAfterItsTicketArrivesLate() async throws {
        let harness = await PairingHarness.ready()
        let gated = GatedCodeSource(script: harness.script)
        let coordinator = LeoDevicePairingCoordinator(
            codes: gated, redeemer: FakeRedeemer(script: harness.script),
            secrets: harness.secrets, identities: harness.identities, deviceName: "x"
        )
        await coordinator.bind(.local, to: PairingHarness.connection)
        let pending = Task { try await coordinator.ensureCredential(for: .local) }
        while !(await gated.isWaiting) { await Task.yield() }

        await coordinator.forget(host: .local)
        await gated.release()

        await #expect(throws: LeoDevicePairingError.self) { try await pending.value }
        #expect(await harness.script.redemptions.isEmpty, "a code minted for a forgotten pairing must not be redeemed")
    }

    @Test func twoConcurrentRepairsOfTheSameRejectedTokenPairOnce() async throws {
        let harness = await PairingHarness.ready()
        _ = try await harness.coordinator.ensureCredential(for: .local)
        await harness.script.holdRedemptions()
        let first = Task { try await harness.coordinator.repair(for: .local, rejecting: "tok-1") }
        while await harness.script.redemptions.count < 2 { await Task.yield() }
        let second = Task { try await harness.coordinator.repair(for: .local, rejecting: "tok-1") }
        for _ in 0..<50 { await Task.yield() }
        await harness.script.release()

        let (a, b) = try await (first.value, second.value)
        #expect(a == b)
        #expect(a.token == "tok-2")
        #expect(await harness.script.redemptions.count == 2, "the second repair joins the first, it does not pair again")
        #expect(await harness.coordinator.bearer(for: .local)() == "tok-2")
    }

    @Test func aRepairWhoseRejectedTokenWasAlreadyReplacedReusesTheNewOne() async throws {
        let harness = await PairingHarness.ready()
        _ = try await harness.coordinator.ensureCredential(for: .local)
        _ = try await harness.coordinator.repair(for: .local, rejecting: "tok-1")

        let late = try await harness.coordinator.repair(for: .local, rejecting: "tok-1")

        #expect(late.token == "tok-2")
        #expect(await harness.script.redemptions.count == 2)
        #expect(await harness.coordinator.bearer(for: .local)() == "tok-2")
    }

    @Test func aNewPairingAfterForgetIsNotSpoiledByTheStaleOneFinishing() async throws {
        let harness = await PairingHarness.ready()
        await harness.script.holdRedemptions()
        let stale = Task { try await harness.coordinator.ensureCredential(for: .local) }
        while await harness.script.redemptions.count < 1 { await Task.yield() }
        await harness.coordinator.forget(host: .local)
        let fresh = Task { try await harness.coordinator.ensureCredential(for: .local) }
        while await harness.script.redemptions.count < 2 { await Task.yield() }
        await harness.script.release()

        await #expect(throws: LeoDevicePairingError.self) { try await stale.value }
        let credential = try await fresh.value
        #expect(credential.token == "tok-2")
        #expect(await harness.coordinator.bearer(for: .local)() == "tok-2")
        #expect(await harness.script.tickets == 2, "the finished pairing is cached, not repeated")
        _ = try await harness.coordinator.ensureCredential(for: .local)
        #expect(await harness.script.tickets == 2)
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
        let harness = await PairingHarness.ready()
        let attempts = Attempts(unauthorizedFirst: 1)
        let result = try await LeoOperatorAnswer.run(host: .local, needsCredential: true, pairing: harness.coordinator) { try await attempts.next() }

        #expect(result == "ok")
        #expect(await attempts.count == 2)
        #expect(await harness.script.redemptions.count == 2)
    }

    @Test func aSecond401IsThrownAfterExactlyTwoPairings() async throws {
        let harness = await PairingHarness.ready()
        let attempts = Attempts(unauthorizedFirst: 5)
        await #expect(throws: LeoChatAnswerError.unauthorized) {
            try await LeoOperatorAnswer.run(host: .local, needsCredential: true, pairing: harness.coordinator) { try await attempts.next() }
        }
        #expect(await attempts.count == 2)
        #expect(await harness.script.redemptions.count == 2)
    }

    @Test func anOrdinaryAnswerWithNoTokenIsSentWithoutPairing() async throws {
        let harness = await PairingHarness.ready()
        let attempts = Attempts(unauthorizedFirst: 0)
        _ = try await LeoOperatorAnswer.run(host: .local, needsCredential: false, pairing: harness.coordinator) { try await attempts.next() }
        #expect(await harness.script.tickets == 0)
    }

    @Test func anOrdinaryAnswerThatGets401IsNotRepaired() async throws {
        let harness = await PairingHarness.ready()
        let attempts = Attempts(unauthorizedFirst: 1)
        await #expect(throws: LeoChatAnswerError.unauthorized) {
            try await LeoOperatorAnswer.run(host: .local, needsCredential: false, pairing: harness.coordinator) { try await attempts.next() }
        }
        #expect(await harness.script.tickets == 0)
    }

    @Test func aPairFailureBeforeTheAnswerStopsTheRequest() async throws {
        let harness = await PairingHarness.ready()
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
