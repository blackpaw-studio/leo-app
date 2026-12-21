import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

// MARK: Pairing fakes (the LeoKit suite's are private to that package)

private actor DeniedScript {
    private(set) var pairings = 0
    private var failure: (any Error)?
    private var gate: CheckedContinuation<Void, Never>?
    private var isHolding = false

    func fail(with error: any Error) { failure = error }
    func hold() { isHolding = true }
    func release() { gate?.resume(); gate = nil; isHolding = false }
    func waitUntilPairing() async { while pairings == 0 { await Task.yield() } }

    func pair() async throws -> LeoPairingGrant {
        pairings += 1
        if isHolding { await withCheckedContinuation { gate = $0 } }
        if let failure { throw failure }
        return LeoPairingGrant(deviceID: "dev-\(pairings)", token: "tok-\(pairings)")
    }
}

private struct DeniedCodes: LeoPairCodeSource {
    func ticket(for host: LeoHostID) async throws -> LeoPairingTicket { LeoPairingTicket(daemonID: "d", pairingCode: "c") }
}

private struct DeniedRedeemer: LeoPairRedeeming {
    let script: DeniedScript
    func redeem(_ ticket: LeoPairingTicket, deviceName: String, host: LeoHostID) async throws -> LeoPairingGrant { try await script.pair() }
}

private final class DeniedSecrets: LeoSecretStoring, @unchecked Sendable {
    private let lock = NSLock()
    private var items: [String: Data] = [:]
    func data(account: String) throws(LeoKeychainError) -> Data? { lock.withLock { items[account] } }
    func set(_ data: Data, account: String) throws(LeoKeychainError) { lock.withLock { items[account] = data } }
    func delete(account: String) throws(LeoKeychainError) { lock.withLock { items[account] = nil } }
}

/// A coordinator whose This Mac is connected, as in the running app.
private func deniedPairing(_ script: DeniedScript) async -> LeoDevicePairingCoordinator {
    let pairing = LeoDevicePairingCoordinator(
        codes: DeniedCodes(), redeemer: DeniedRedeemer(script: script), secrets: DeniedSecrets(),
        identities: LeoDaemonIdentityStore(defaults: LeoInMemoryDefaults()), deviceName: "Leo for Mac (Test)"
    )
    await pairing.bind(.local, to: "test-connection")
    return pairing
}

private func deniedPermissionCard(_ id: String = "p", denied: Bool, state: String = "open") throws -> LeoChatMessage {
    let json = """
    {"id":"\(id)","agent":"alpha","direction":"out","kind":"permission","text":"Bash: rm -rf build","state":"\(state)","ts":1,
     "input":{"type":"buttons","options":[{"value":"allow","label":"Approve"},{"value":"deny","label":"Deny"}]},
     "permission":{"tool":"Bash","summary":"rm -rf build","denied":\(denied),"reason":"Destructive"}}
    """
    return try JSONDecoder().decode(LeoChatMessage.self, from: Data(json.utf8))
}

// MARK: The answer wrapper

@Suite(.timeLimit(.minutes(1)))
struct LeoDeniedAnswerOutcomeTests {
    private actor Attempts {
        private(set) var count = 0
        private var rejections: Int
        init(rejections: Int = 0) { self.rejections = rejections }
        func next() throws -> LeoChatMessage? {
            count += 1
            if rejections > 0 { rejections -= 1; throw LeoChatAnswerError.unauthorized }
            return nil
        }
    }

    private func approval(_ script: DeniedScript, denied: Bool) async throws -> LeoChatAnswering.Approval {
        try #require(LeoChatAnswering.Approval(host: .local, message: try deniedPermissionCard(denied: denied), pairing: await deniedPairing(script)))
    }

    @Test func aDeniedCardWithNoTokenPairsThenAnswers() async throws {
        let script = DeniedScript()
        let attempts = Attempts()
        let outcome = await LeoChatAnswering.perform(approval: try await approval(script, denied: true)) { try await attempts.next() }
        #expect(outcome == .answered(nil))
        #expect(await script.pairings == 1)
        #expect(await attempts.count == 1)
    }

    @Test func aRevokedTokenRepairsOnceAndRetries() async throws {
        let script = DeniedScript()
        let attempts = Attempts(rejections: 1)
        let outcome = await LeoChatAnswering.perform(approval: try await approval(script, denied: true)) { try await attempts.next() }
        #expect(outcome == .answered(nil))
        #expect(await script.pairings == 2)
        #expect(await attempts.count == 2)
    }

    @Test func aTokenRejectedTwiceIsAFailureAfterExactlyTwoPairings() async throws {
        let script = DeniedScript()
        let attempts = Attempts(rejections: 9)
        let outcome = await LeoChatAnswering.perform(approval: try await approval(script, denied: true)) { try await attempts.next() }
        guard case .failed = outcome else { Issue.record("expected a failure, got \(outcome)"); return }
        #expect(await script.pairings == 2)
    }

    @Test func rateLimitingReadsAsTheSpecsSentence() async throws {
        let script = DeniedScript()
        await script.fail(with: LeoDevicePairingError.rateLimited)
        let outcome = await LeoChatAnswering.perform(approval: try await approval(script, denied: true)) { nil }
        #expect(outcome == .failed("Too many pairing attempts, try again in a minute"))
    }

    @Test func aDaemonWithPairingOffReadsAsTheSpecsSentence() async throws {
        let script = DeniedScript()
        await script.fail(with: LeoDevicePairingError.devicesUnavailable)
        let outcome = await LeoChatAnswering.perform(approval: try await approval(script, denied: true)) { nil }
        #expect(outcome == .failed("This daemon has device pairing turned off (web.enabled)"))
    }

    @Test func anOrdinaryCardNeverPairs() async throws {
        let script = DeniedScript()
        let attempts = Attempts()
        let outcome = await LeoChatAnswering.perform(approval: try await approval(script, denied: false)) { try await attempts.next() }
        #expect(outcome == .answered(nil))
        #expect(await script.pairings == 0)
    }

    @Test func aSettledCardStillReadsAsSettled() async throws {
        let outcome = await LeoChatAnswering.perform(approval: try await approval(DeniedScript(), denied: false)) { throw LeoChatAnswerError.settled }
        #expect(outcome == .settled)
    }
}

// MARK: The pane's in-flight state

@MainActor @Suite(.timeLimit(.minutes(1)))
struct LeoDeniedCardPaneTests {
    private static let alpha = LeoAgentID(host: .local, name: "alpha")

    @Test func theTappedButtonIsAnsweringWhilePairingAndClearedAfterwards() async throws {
        let client = FakeChatClient()
        let script = DeniedScript()
        await script.hold()
        await client.enqueuePage([try deniedPermissionCard(denied: true)])
        let model = LeoChatPaneModel(
            clients: [.local: client], recorder: FakeVoiceRecorder(),
            attachmentDirectory: FileManager.default.temporaryDirectory.appending(path: "leo-denied-\(UUID().uuidString)"),
            pairing: await deniedPairing(script)
        )
        await model.show(Self.alpha)

        let answer = Task { await model.choose(messageID: "p", value: "allow") }
        await script.waitUntilPairing()
        #expect(model.answering == ["p"])
        #expect(model.answeringValue == ["p": "allow"])

        await script.release()
        await answer.value
        #expect(model.answering.isEmpty)
        #expect(model.answeringValue.isEmpty)
        #expect(await client.answers.map(\.answer) == [.choice("allow")])
        #expect(model.timeline.message(id: "p")?.state == "answered")
    }

    @Test func aPairingFailureShowsTheCouldntAnswerNotice() async throws {
        let client = FakeChatClient()
        let script = DeniedScript()
        await script.fail(with: LeoDevicePairingError.rateLimited)
        await client.enqueuePage([try deniedPermissionCard(denied: true)])
        let model = LeoChatPaneModel(
            clients: [.local: client], recorder: FakeVoiceRecorder(),
            attachmentDirectory: FileManager.default.temporaryDirectory.appending(path: "leo-denied-\(UUID().uuidString)"),
            pairing: await deniedPairing(script)
        )
        await model.show(Self.alpha)

        await model.choose(messageID: "p", value: "allow")

        #expect(model.notice == "Couldn't answer: Too many pairing attempts, try again in a minute")
        #expect(await client.answers.isEmpty)
        #expect(model.timeline.message(id: "p")?.state == "open")
    }
}

// MARK: Closed-card presentation

struct LeoDeniedCardClosedSymbolTests {
    @Test(arguments: [
        ("answered", "used", "checkmark.seal"), ("answered", "revoked", "xmark.circle"),
        ("answered", "expired", "clock.badge.xmark"), ("expired", nil, "clock.badge.xmark"),
    ] as [(String, String?, String)])
    func eachClosedStateHasItsOwnIcon(_ state: String, _ reason: String?, _ symbol: String) throws {
        let base = try deniedPermissionCard(denied: true, state: state)
        let message = LeoChatMessage(
            id: base.id, agent: base.agent, direction: base.direction, kind: base.kind, text: base.text, state: state,
            answer: state == "answered" ? LeoChatAnswer(values: ["allow"]) : nil, ts: base.ts, input: base.input,
            closedReason: reason, permission: base.permission
        )
        #expect(LeoChatAskControls<LeoChatPaneModel>.closedSymbol(for: message) == symbol)
        #expect(LeoChatClosedLabel.text(for: message) != nil)
    }
}
