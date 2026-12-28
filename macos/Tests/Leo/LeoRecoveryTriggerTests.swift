import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Wake, a network change and app activation each say the link may have
/// changed: connected remotes get one `/health` probe, and failed ones retry
/// at once instead of waiting out their backoff.
@Suite(.serialized, .timeLimit(.minutes(1)))
@MainActor struct LeoRecoveryTriggerTests {
    private typealias Support = LeoMachineRegistryTestSupport

    @Test(arguments: [LeoRecoveryTrigger.wake, .pathChange, .activation])
    func triggerProbesConnectedAndRetriesFailedAtOnce(_ trigger: LeoRecoveryTrigger) async throws {
        let defaults = LeoInMemoryDefaults()
        try Support.save([Support.host("a"), Support.host("b")], to: defaults)
        let tunnels = LeoFakeTunnels()
        tunnels.script("evan@b", .fails("refused"), .ready)
        let sleeper = LeoManualSleeper()
        let triggers = LeoManualRecoveryTriggers()
        let transport = LeoHealthRecordingTransport()
        let registry = LeoMachineRegistry.isolatedForTesting(
            defaults: defaults, tunnels: tunnels, sleeper: sleeper, recoveryTriggers: triggers, transport: transport
        )
        registry.start(flavor: .socketEvents)
        try await until { @MainActor in registry.status(for: .remote("a")) == .connected && sleeper.pendingCount == 1 }
        guard case .connected(let aSocket)? = registry.connectionState(for: .remote("a")) else {
            Issue.record("a is not connected")
            return
        }
        let probesBefore = transport.healthPaths.filter { $0 == aSocket }.count

        triggers.fire(trigger)

        try await until("b was not retried at once") { @MainActor in
            tunnels.tunnels("evan@b").count == 2 && registry.status(for: .remote("b")) == .connected
        }
        try await until("a was never probed") { transport.healthPaths.filter { $0 == aSocket }.count == probesBefore + 1 }
        #expect(tunnels.tunnels("evan@a").count == 1)
        #expect(tunnels.tunnels("evan@a").map(\.terminationCount) == [0])
        #expect(sleeper.pendingCount == 0, "b's backoff wait was skipped, not left to fire again")
        registry.shutdown()
    }

    /// The probe a trigger sends counts with the redials' probes: three
    /// misses in a row, from any source, rebuild the tunnel.
    @Test func missedRecoveryProbesRebuildTheTunnel() async throws {
        let defaults = LeoInMemoryDefaults()
        try Support.save([Support.host("a")], to: defaults)
        let tunnels = LeoFakeTunnels()
        let triggers = LeoManualRecoveryTriggers()
        let transport = LeoHealthRecordingTransport(answers: [false, false, false])
        let registry = LeoMachineRegistry.isolatedForTesting(
            defaults: defaults, tunnels: tunnels, recoveryTriggers: triggers, transport: transport
        )
        registry.start(flavor: .socketEvents)
        try await until { @MainActor in registry.status(for: .remote("a")) == .connected }
        let probesBefore = transport.healthPaths.count

        for probe in 1...3 {
            triggers.fire(.wake)
            try await until("probe \(probe) never ran") { transport.healthPaths.count == probesBefore + probe }
        }

        try await until("three missed probes never rebuilt the tunnel") { tunnels.tunnels("evan@a").first?.terminationCount == 1 }
        registry.shutdown()
    }

    /// A Wi-Fi drop fires wake, path and activation reports together; their
    /// probes share one answer, so the drop counts as one miss, not three.
    @Test func triggersArrivingTogetherShareOneHealthProbeAndCountOneMiss() async throws {
        let defaults = LeoInMemoryDefaults()
        try Support.save([Support.host("a")], to: defaults)
        let tunnels = LeoFakeTunnels()
        let triggers = LeoManualRecoveryTriggers()
        let transport = LeoHealthRecordingTransport(answers: [false, false])
        let registry = LeoMachineRegistry.isolatedForTesting(
            defaults: defaults, tunnels: tunnels, recoveryTriggers: triggers, transport: transport
        )
        registry.start(flavor: .socketEvents)
        try await until { @MainActor in registry.status(for: .remote("a")) == .connected }
        let probesBefore = transport.healthPaths.count
        transport.hold()

        triggers.fire(.wake)
        triggers.fire(.pathChange)
        triggers.fire(.activation)
        try await until("the first trigger never probed") { transport.healthPaths.count >= probesBefore + 1 }
        for _ in 0..<50 { await Task.yield() }
        #expect(transport.healthPaths.count == probesBefore + 1, "a trigger started a second probe while one was outstanding")
        transport.release(healthy: false)
        for _ in 0..<50 { await Task.yield() }
        #expect(tunnels.tunnels("evan@a").first?.terminationCount == 0, "one drop counted as three misses")

        triggers.fire(.wake)
        try await until("the second miss never probed") { transport.healthPaths.count == probesBefore + 2 }
        for _ in 0..<50 { await Task.yield() }
        #expect(tunnels.tunnels("evan@a").first?.terminationCount == 0, "two misses rebuilt the tunnel")

        triggers.fire(.wake)
        try await until("the third miss in a row never rebuilt the tunnel") { tunnels.tunnels("evan@a").first?.terminationCount == 1 }
        registry.shutdown()
    }

    @Test func thisMacIsNotProbedByTheRegistry() async throws {
        let triggers = LeoManualRecoveryTriggers()
        let transport = LeoHealthRecordingTransport()
        let registry = LeoMachineRegistry.isolatedForTesting(recoveryTriggers: triggers, transport: transport)
        registry.start(flavor: .socketEvents)
        try await until { @MainActor in registry.status(for: .local) == .connected }

        triggers.fire(.wake)
        triggers.fire(.pathChange)

        #expect(transport.healthPaths.isEmpty, "This Mac keeps its own wake liveness check")
        registry.shutdown()
    }

    // MARK: - Attempts started while the user was away

    /// The 1Password agent holds its prompt for an app in the background, so
    /// an attempt started there waits until it times out. Coming back to Leo
    /// restarts it, with its backoff started over. No unlock report is
    /// needed: activation alone is enough, even if the screen still reads
    /// locked when the attempt started.
    @Test(arguments: [(false, false), (false, true), (true, true)])
    func anAttemptStartedWhileAwayRestartsOnActivation(_ start: (isAppActive: Bool, isScreenLocked: Bool)) async throws {
        let defaults = LeoInMemoryDefaults()
        try Support.save([Self.homeHost], to: defaults)
        let runner = LeoHangingHomeRunner(hangingTarget: "evan@b", immediateFailures: 1)
        let attention = LeoFakeAttention()
        attention.isAppActive = start.isAppActive
        attention.isScreenLocked = start.isScreenLocked
        let sleeper = LeoManualSleeper()
        let triggers = LeoManualRecoveryTriggers()
        let registry = LeoMachineRegistry.isolatedForTesting(
            defaults: defaults, runner: runner, sleeper: sleeper, recoveryTriggers: triggers, attention: attention
        )
        registry.start(flavor: .socketEvents)
        try await until("the first failure was never scheduled") { sleeper.pendingCount == 1 }
        sleeper.fireAll()
        try await until("the retry never ran ssh") { await runner.hungCalls == 1 }

        attention.isAppActive = true
        triggers.fire(.activation)

        try await until("the stuck attempt was not restarted") { await runner.hungCalls == 2 }
        // The signature dialog hands focus back, with the lock state
        // possibly still stale: the restarted attempt must survive it.
        triggers.fire(.activation)
        await settle()
        #expect(await runner.cancelledCalls == 1)
        #expect(await runner.pendingCalls == 1, "two signature requests pending for one machine")
        await runner.release()
        try await until("the restarted attempt never failed") { sleeper.requested.count == 2 }
        #expect(sleeper.requested == [.seconds(1), .seconds(1)], "the restart did not start the backoff over")
        registry.shutdown()
    }

    @Test func aRetryMadeBecauseTheUserReturnedSurvivesTheNextActivation() async throws {
        let defaults = LeoInMemoryDefaults()
        try Support.save([Self.homeHost], to: defaults)
        let runner = LeoHangingHomeRunner(hangingTarget: "evan@b", immediateFailures: 1)
        let attention = LeoFakeAttention()
        attention.isScreenLocked = true
        let sleeper = LeoManualSleeper()
        let triggers = LeoManualRecoveryTriggers()
        let registry = LeoMachineRegistry.isolatedForTesting(
            defaults: defaults, runner: runner, sleeper: sleeper, recoveryTriggers: triggers, attention: attention
        )
        registry.start(flavor: .socketEvents)
        try await until("the first failure was never scheduled") { sleeper.pendingCount == 1 }
        triggers.fire(.activation)
        try await until("activation never retried") { await runner.hungCalls == 1 }

        triggers.fire(.activation)

        await settle()
        #expect(await runner.cancelledCalls == 0)
        registry.shutdown()
    }

    @Test func aManualReconnectCountsAsTheUserBeingThere() async throws {
        let hanging = try await hangingRegistry(isScreenLocked: true)
        hanging.registry.reconnect(.remote("b"))
        try await until("Reconnect never ran ssh") { await hanging.runner.hungCalls == 2 }

        hanging.triggers.fire(.activation)

        await settle()
        #expect(await hanging.runner.cancelledCalls == 1, "only Reconnect's own cancel")
        hanging.registry.shutdown()
    }

    /// The report arrives a hop later: if Leo is already in the background
    /// again, the next activation is the one that restarts.
    @Test func anActivationThatNoLongerFindsLeoActiveRestartsNothing() async throws {
        let hanging = try await hangingRegistry(isAppActive: false)

        hanging.triggers.fire(.activation)

        await settle()
        #expect(await hanging.runner.cancelledCalls == 0)
        hanging.registry.shutdown()
    }

    /// The 1Password dialog takes focus from Leo and gives it back: the
    /// attempt it is asking about must survive that.
    @Test func anAttemptStartedWhilePresentSurvivesDeactivateThenActivate() async throws {
        let hanging = try await hangingRegistry()

        hanging.attention.isAppActive = false
        hanging.attention.isAppActive = true
        hanging.triggers.fire(.activation)

        await settle()
        #expect(await hanging.runner.cancelledCalls == 0)
        #expect(await hanging.runner.hungCalls == 1)
        hanging.registry.shutdown()
    }

    /// An attempt that went to the background after it started is left alone
    /// too: only where it started counts.
    @Test func anAttemptStartedWhilePresentIsNotRestartedByUnlock() async throws {
        let hanging = try await hangingRegistry()

        hanging.attention.isScreenLocked = true
        hanging.attention.isScreenLocked = false
        hanging.triggers.fire(.unlock)

        await settle()
        #expect(await hanging.runner.cancelledCalls == 0)
        hanging.registry.shutdown()
    }

    @Test func unlockRestartsAnAttemptStartedWhileLocked() async throws {
        let hanging = try await hangingRegistry(isScreenLocked: true)

        hanging.attention.isScreenLocked = false
        hanging.triggers.fire(.unlock)

        try await until("the locked attempt was not restarted") { await hanging.runner.hungCalls == 2 }
        #expect(await hanging.runner.cancelledCalls == 1)
        hanging.registry.shutdown()
    }

    @Test func unlockWithLeoInTheBackgroundRestartsNothing() async throws {
        let hanging = try await hangingRegistry(isAppActive: false)

        hanging.triggers.fire(.unlock)

        await settle()
        #expect(await hanging.runner.cancelledCalls == 0)
        #expect(await hanging.runner.hungCalls == 1)
        hanging.registry.shutdown()
    }

    @Test(arguments: [LeoRecoveryTrigger.wake, .pathChange])
    func wakeAndPathChangeLeaveAnAttemptInFlight(_ trigger: LeoRecoveryTrigger) async throws {
        let hanging = try await hangingRegistry(isAppActive: false)

        hanging.attention.isAppActive = true
        hanging.triggers.fire(trigger)

        await settle()
        #expect(await hanging.runner.cancelledCalls == 0)
        hanging.registry.shutdown()
    }

    /// The other place an attempt's ssh can wait on a signature: the tunnel.
    @Test func activationReplacesATunnelStartedInTheBackground() async throws {
        let defaults = LeoInMemoryDefaults()
        try Support.save([Support.host("a")], to: defaults)
        let tunnels = LeoFakeTunnels()
        tunnels.script("evan@a", .hangs, .ready)
        let attention = LeoFakeAttention()
        attention.isAppActive = false
        let triggers = LeoManualRecoveryTriggers()
        let registry = LeoMachineRegistry.isolatedForTesting(
            defaults: defaults, tunnels: tunnels, recoveryTriggers: triggers, attention: attention
        )
        registry.start(flavor: .socketEvents)
        try await until("a's tunnel never launched") { tunnels.tunnels("evan@a").count == 1 }

        attention.isAppActive = true
        triggers.fire(.activation)

        try await until("the stuck tunnel was not replaced") { @MainActor in registry.status(for: .remote("a")) == .connected }
        #expect(tunnels.tunnels("evan@a").map(\.terminationCount) == [1, 0])
        registry.shutdown()
    }

    private static var homeHost: LeoHostConfiguration { Support.host("b", remoteSocketPath: "~/leo.sock") }

    private struct Hanging {
        let registry: LeoMachineRegistry
        let runner: LeoHangingHomeRunner
        let triggers: LeoManualRecoveryTriggers
        let attention: LeoFakeAttention
    }

    /// A started registry whose one remote is waiting on its home lookup.
    private func hangingRegistry(isAppActive: Bool = true, isScreenLocked: Bool = false) async throws -> Hanging {
        let defaults = LeoInMemoryDefaults()
        try Support.save([Self.homeHost], to: defaults)
        let runner = LeoHangingHomeRunner(hangingTarget: "evan@b")
        let attention = LeoFakeAttention()
        attention.isAppActive = isAppActive
        attention.isScreenLocked = isScreenLocked
        let triggers = LeoManualRecoveryTriggers()
        let registry = LeoMachineRegistry.isolatedForTesting(
            defaults: defaults, runner: runner, recoveryTriggers: triggers, attention: attention
        )
        registry.start(flavor: .socketEvents)
        try await until("b's ssh never ran") { await runner.hungCalls == 1 }
        return Hanging(registry: registry, runner: runner, triggers: triggers, attention: attention)
    }

    /// Lets a trigger's hop to the main actor, and anything it starts, run.
    private func settle() async {
        for _ in 0..<200 { await Task.yield() }
    }

    // MARK: - System sources

    @Test func systemTriggersReportWakeAndActivation() {
        let wake = NotificationCenter()
        let activation = NotificationCenter()
        let fired = LeoLockedLog<LeoRecoveryTrigger>()
        let token = LeoSystemRecoveryTriggers(wakeCenter: wake, activationCenter: activation, unlockCenter: NotificationCenter()).start { fired.append($0) }

        wake.post(name: NSWorkspace.didWakeNotification, object: nil)
        activation.post(name: NSApplication.didBecomeActiveNotification, object: nil)

        #expect(fired.values == [.wake, .activation])
        withExtendedLifetime(token) {}
    }

    @Test func systemTriggersReportScreenUnlock() {
        let unlock = NotificationCenter()
        let fired = LeoLockedLog<LeoRecoveryTrigger>()
        let token = LeoSystemRecoveryTriggers(
            wakeCenter: NotificationCenter(), activationCenter: NotificationCenter(), unlockCenter: unlock
        ).start { fired.append($0) }

        unlock.post(name: Notification.Name("com.apple.screenIsUnlocked"), object: nil)

        #expect(fired.values == [.unlock])
        withExtendedLifetime(token) {}
    }

    @Test func systemTriggersReportOnlyMeaningfulPathChanges() {
        let monitor = LeoFakePathMonitor()
        let fired = LeoLockedLog<LeoRecoveryTrigger>()
        let token = LeoSystemRecoveryTriggers(
            wakeCenter: NotificationCenter(), activationCenter: NotificationCenter(), unlockCenter: NotificationCenter(), pathMonitor: monitor
        ).start { fired.append($0) }
        let wifi = LeoNetworkPathSnapshot(isSatisfied: true, interfaces: ["en0"])

        monitor.send(wifi)
        monitor.send(wifi)
        #expect(fired.values.isEmpty, "the first snapshot is a baseline and a repeat is not a change")
        monitor.send(LeoNetworkPathSnapshot(isSatisfied: true, interfaces: ["en0", "en1"]))

        #expect(fired.values == [.pathChange])
        withExtendedLifetime(token) {}
    }
}

struct LeoNetworkPathSnapshotTests {
    private let wifi = LeoNetworkPathSnapshot(isSatisfied: true, interfaces: ["en0"])

    @Test func theFirstSnapshotIsNeverAChange() {
        #expect(!wifi.isMeaningfulChange(from: nil))
    }

    @Test func anIdenticalSnapshotIsNotAChange() {
        #expect(!wifi.isMeaningfulChange(from: LeoNetworkPathSnapshot(isSatisfied: true, interfaces: ["en0"])))
    }

    @Test func gainingOrLosingConnectivityIsAChange() {
        let offline = LeoNetworkPathSnapshot(isSatisfied: false, interfaces: ["en0"])
        #expect(offline.isMeaningfulChange(from: wifi))
        #expect(wifi.isMeaningfulChange(from: offline))
    }

    @Test func aDifferentInterfaceSetIsAChange() {
        #expect(LeoNetworkPathSnapshot(isSatisfied: true, interfaces: ["en1"]).isMeaningfulChange(from: wifi))
        #expect(LeoNetworkPathSnapshot(isSatisfied: true, interfaces: ["en0", "utun3"]).isMeaningfulChange(from: wifi))
    }
}

/// A trigger source the test fires by hand.
final class LeoManualRecoveryTriggers: LeoRecoveryTriggerSource, @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (@Sendable (LeoRecoveryTrigger) -> Void)?

    func start(_ fire: @escaping @Sendable (LeoRecoveryTrigger) -> Void) -> AnyObject {
        lock.withLock { handler = fire }
        return NSObject()
    }

    func fire(_ trigger: LeoRecoveryTrigger) { lock.withLock { handler }?(trigger) }
}

final class LeoFakePathMonitor: LeoNetworkPathMonitoring, @unchecked Sendable {
    private let lock = NSLock()
    private var update: (@Sendable (LeoNetworkPathSnapshot) -> Void)?

    func start(_ update: @escaping @Sendable (LeoNetworkPathSnapshot) -> Void) -> AnyObject {
        lock.withLock { self.update = update }
        return NSObject()
    }

    func send(_ snapshot: LeoNetworkPathSnapshot) { lock.withLock { update }?(snapshot) }
}

/// Answers `/health` from a script (healthy once it runs out) and records
/// the socket of every probe. `hold()` parks every probe until `release`,
/// so a test can have several in flight at once.
final class LeoHealthRecordingTransport: LeoDaemonTransport, @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [Bool]
    private var paths: [String] = []
    private var isHolding = false
    private var held: [CheckedContinuation<Bool, Never>] = []

    init(answers: [Bool] = []) { self.answers = answers }

    var healthPaths: [String] { lock.withLock { paths } }

    func hold() { lock.withLock { isHolding = true } }

    /// Answers every parked probe, and stops parking new ones.
    func release(healthy: Bool) {
        let parked = lock.withLock { () -> [CheckedContinuation<Bool, Never>] in
            isHolding = false
            defer { held = [] }
            return held
        }
        parked.forEach { $0.resume(returning: healthy) }
    }

    func send(_ request: LeoHTTPRequest, socketPath: String, timeout _: TimeInterval) async throws -> LeoHTTPResponse {
        let scripted: Bool? = lock.withLock {
            paths.append(socketPath)
            return isHolding ? nil : (answers.isEmpty ? true : answers.removeFirst())
        }
        let healthy: Bool
        if let scripted {
            healthy = scripted
        } else {
            healthy = await withCheckedContinuation { continuation in
                lock.withLock { held.append(continuation) }
            }
        }
        return LeoHTTPResponse(status: healthy ? 200 : 503, body: Data())
    }
}
