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

    // MARK: - System sources

    @Test func systemTriggersReportWakeAndActivation() {
        let wake = NotificationCenter()
        let activation = NotificationCenter()
        let fired = LeoLockedLog<LeoRecoveryTrigger>()
        let token = LeoSystemRecoveryTriggers(wakeCenter: wake, activationCenter: activation).start { fired.append($0) }

        wake.post(name: NSWorkspace.didWakeNotification, object: nil)
        activation.post(name: NSApplication.didBecomeActiveNotification, object: nil)

        #expect(fired.values == [.wake, .activation])
        withExtendedLifetime(token) {}
    }

    @Test func systemTriggersReportOnlyMeaningfulPathChanges() {
        let monitor = LeoFakePathMonitor()
        let fired = LeoLockedLog<LeoRecoveryTrigger>()
        let token = LeoSystemRecoveryTriggers(
            wakeCenter: NotificationCenter(), activationCenter: NotificationCenter(), pathMonitor: monitor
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
