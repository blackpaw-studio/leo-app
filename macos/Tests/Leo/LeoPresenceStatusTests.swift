import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The controller publishes why phone pushes are or aren't being held.
@MainActor struct LeoPresenceStatusTests {
    private let clock = LeoStepClock()
    private let hosts = CurrentValueSubject<Set<LeoHostID>, Never>([])
    private let system: LeoFakePresenceSystem
    private let local = LeoFakePresenceDaemon()
    private let old: LeoFakePresenceDaemon
    private let controller: LeoPresenceController
    private let toggle = ToggleBox()
    private let settings = LeoFakeNotificationSettings()
    private let mars = LeoHostID.remote("mars")

    final class ToggleBox { var isOn = true }

    /// `mars` is a daemon that predates presence unless it is given no failure.
    init(marsIsOld: Bool = true) {
        let clock = clock
        let system = LeoFakePresenceSystem(clock: clock)
        let local = local
        let old = LeoFakePresenceDaemon(failure: marsIsOld ? LeoPresenceError.unsupported : nil)
        let toggle = toggle
        let mars = mars
        self.system = system
        self.old = old
        controller = LeoPresenceController(
            system: system, isToggleOn: { toggle.isOn }, settings: settings, sleepGate: nil,
            connectedHosts: hosts.eraseToAnyPublisher(),
            client: { $0 == .local ? local : ($0 == mars ? old : nil) }, clientID: UUID(),
            uptime: { clock.now }, sleep: { try await clock.sleep($0) })
    }

    private func connect(_ connected: Set<LeoHostID>) async {
        hosts.send(connected)
        await clock.settle()
        await controller.drain()
    }

    private func advance(_ seconds: TimeInterval) async {
        await clock.advance(by: seconds)
        await controller.drain()
    }

    @Test func aSuccessfulPutMarksTheHostClaimed() async {
        controller.start()
        await connect([.local])
        #expect(controller.status.claimed == [.local])
        #expect(controller.status.connected == [.local])
        #expect(controller.status.isToggleOn)
        #expect(controller.status.permission == .allowed)
        #expect(!controller.status.isAway)
    }

    @Test func aDaemonWithoutPresenceRoutesIsListedAsUnsupportedNotClaimed() async {
        controller.start()
        await connect([.local, mars])
        #expect(controller.status.unsupported == [mars])
        #expect(controller.status.claimed == [.local])
    }

    @Test func connectingProbesSupportEvenWhileAlertsAreOff() async {
        toggle.isOn = false
        controller.start()
        await connect([.local, mars])
        #expect(await old.calls.isEmpty)
        #expect(await old.probes == 1)
        #expect(controller.status.unsupported == [mars])
        #expect(controller.status.claimed.isEmpty)
        #expect(!controller.status.isToggleOn)
    }

    @Test func aSupportingDaemonIsNotListedAsUnsupportedAfterTheProbe() async {
        toggle.isOn = false
        controller.start()
        await connect([.local])
        #expect(await local.probes == 1)
        #expect(controller.status.unsupported.isEmpty)
    }

    @Test func eachConnectionProbesOnceAndAReconnectProbesAgain() async {
        controller.start()
        await connect([.local])
        await connect([.local, mars])
        #expect(await local.probes == 1)
        #expect(await old.probes == 1)
        await connect([.local])
        #expect(controller.status.unsupported.isEmpty)
        await connect([.local, mars])
        #expect(await old.probes == 2)
        #expect(controller.status.unsupported == [mars])
    }

    @Test func goingIdleMarksAwayAndEmptiesClaimed() async {
        controller.start()
        await connect([.local])
        await advance(120)
        #expect(controller.status.isAway)
        #expect(controller.status.claimed.isEmpty)
    }

    @Test func turningAlertsOffIsNotAway() async {
        controller.start()
        await connect([.local])
        toggle.isOn = false
        controller.toggleChanged()
        await clock.settle()
        await controller.drain()
        #expect(!controller.status.isToggleOn)
        #expect(!controller.status.isAway)
        #expect(controller.status.claimed.isEmpty)
    }

    @Test func aPermissionChangeReachesStatus() async {
        controller.start()
        await connect([.local])
        settings.permission = .alertsOff
        controller.refreshAuthorization()
        await clock.settle()
        await controller.drain()
        #expect(controller.status.permission == .alertsOff)
        #expect(controller.status.claimed.isEmpty)
        #expect(!controller.status.isAway)
    }
}
