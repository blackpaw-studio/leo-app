import Combine
import Foundation
import Testing
import UserNotifications

@testable import Ghostty
@testable import LeoKit

/// The Mac tells every connected host it is present while notifications are on,
/// the screen is unlocked and there was input within two minutes.
@MainActor struct LeoPresenceControllerTests {
    private let clock = LeoStepClock()
    private let hosts = CurrentValueSubject<Set<LeoHostID>, Never>([])
    private let system: LeoFakePresenceSystem
    private let local = LeoFakePresenceDaemon()
    private let remote: LeoFakePresenceDaemon
    private let controller: LeoPresenceController
    private let toggle = ToggleBox()
    private let settings = LeoFakeNotificationSettings()
    private let gate = LeoFakeSleepGate()
    private let mars = LeoHostID.remote("mars")

    final class ToggleBox { var isOn = true }

    init(remoteFailure: (any Error)? = nil) {
        let clock = clock
        let system = LeoFakePresenceSystem(clock: clock)
        let local = local
        let remote = LeoFakePresenceDaemon(failure: remoteFailure)
        let toggle = toggle
        let mars = mars
        self.system = system
        self.remote = remote
        controller = LeoPresenceController(
            system: system, isToggleOn: { toggle.isOn }, settings: settings, sleepGate: gate, connectedHosts: hosts.eraseToAnyPublisher(),
            client: { $0 == .local ? local : ($0 == mars ? remote : nil) }, clientID: UUID(),
            uptime: { clock.now }, sleep: { try await clock.sleep($0) })
    }

    private func connect(_ connected: Set<LeoHostID>) async {
        hosts.send(connected)
        await settle()
    }

    private func settle() async {
        await clock.settle()
        await controller.drain()
    }

    private func advance(_ seconds: TimeInterval) async {
        await clock.advance(by: seconds)
        await controller.drain()
    }

    @Test func gainingPresencePutsEveryConnectedHost() async {
        controller.start()
        await connect([.local, mars])
        #expect(await local.calls == ["put"])
        #expect(await remote.calls == ["put"])
    }

    @Test func aHeartbeatFollowsEverySixtySeconds() async {
        controller.start()
        await connect([.local, mars])
        await advance(59)
        #expect(await local.calls == ["put"])
        await advance(1)
        #expect(await local.calls == ["put", "put"])
        #expect(await remote.calls == ["put", "put"])
    }

    @Test func goingIdleWithdrawsPresenceFromEveryHost() async {
        controller.start()
        await connect([.local, mars])
        await advance(120)
        #expect(await local.calls.last == "delete")
        #expect(await remote.calls.last == "delete")
        let count = await local.calls.count
        await advance(600)
        #expect(await local.calls.count == count)
    }

    @Test func inputKeepsPresenceAlive() async {
        controller.start()
        await connect([.local])
        await advance(100)
        system.userDidInput()
        await advance(100)
        #expect(await local.calls.allSatisfy { $0 == "put" })
    }

    @Test func lockingTheScreenWithdrawsPresence() async {
        controller.start()
        await connect([.local, mars])
        system.isScreenLocked = true
        system.fire(.locked)
        await settle()
        #expect(await local.calls == ["put", "delete"])
        #expect(await remote.calls == ["put", "delete"])
    }

    @Test func unlockingBringsPresenceBack() async {
        controller.start()
        await connect([.local])
        system.isScreenLocked = true
        system.fire(.locked)
        system.isScreenLocked = false
        system.userDidInput()
        system.fire(.unlocked)
        await settle()
        #expect(await local.calls == ["put", "delete", "put"])
    }

    @Test func sleepWithdrawsAndWakeRestores() async {
        controller.start()
        await connect([.local])
        system.fire(.willSleep)
        await settle()
        #expect(await local.calls == ["put", "delete"])
        system.userDidInput()
        system.fire(.didWake)
        await settle()
        #expect(await local.calls == ["put", "delete", "put"])
    }

    @Test func turningNotificationsOffWithdrawsPresenceForGood() async {
        controller.start()
        await connect([.local, mars])
        toggle.isOn = false
        controller.toggleChanged()
        await settle()
        #expect(await local.calls == ["put", "delete"])
        await advance(600)
        #expect(await local.calls == ["put", "delete"])
        #expect(await remote.calls == ["put", "delete"])
    }

    @Test func theSystemWaitsForTheDeletesBeforeItSleeps() async {
        controller.start()
        await connect([.local, mars])
        #expect(await local.calls == ["put"])
        await gate.sleep()
        // By the time the system is let go, every host has seen its DELETE.
        #expect(await local.calls == ["put", "delete"])
        #expect(await remote.calls == ["put", "delete"])
    }

    @Test func sleepIsLetThroughAtOnceWhenThereIsNothingToWithdraw() async {
        toggle.isOn = false
        controller.start()
        await connect([.local])
        await gate.sleep()
        #expect(await local.calls.isEmpty)
    }

    @Test func sleepIsLetThroughAfterQuit() async {
        controller.start()
        await connect([.local])
        await controller.relinquish()
        await gate.sleep()
        #expect(await local.calls == ["put", "delete"])
    }

    @Test func revokedNotificationPermissionWithdrawsPresence() async {
        controller.start()
        await connect([.local, mars])
        settings.isAuthorized = false
        controller.refreshAuthorization()
        await settle()
        #expect(await local.calls == ["put", "delete"])
        #expect(await remote.calls == ["put", "delete"])
        await advance(600)
        #expect(await local.calls == ["put", "delete"])
    }

    @Test func grantingPermissionLaterBringsPresenceBack() async {
        settings.isAuthorized = false
        controller.start()
        await connect([.local])
        #expect(await local.calls.isEmpty)
        settings.isAuthorized = true
        controller.refreshAuthorization()
        await settle()
        #expect(await local.calls == ["put"])
    }

    @Test func nothingIsSentWhileNotificationsAreOff() async {
        toggle.isOn = false
        controller.start()
        await connect([.local, mars])
        await advance(300)
        #expect(await local.calls.isEmpty)
    }

    @Test func aHostThatConnectsMidPresenceGetsAnImmediatePut() async {
        controller.start()
        await connect([.local])
        await advance(10)
        await connect([.local, mars])
        #expect(await remote.calls == ["put"])
        #expect(await local.calls == ["put"])
    }

    @Test func oneHostWithoutPresenceRoutesDoesNotStopTheOthers() async {
        let failing = LeoPresenceControllerTests(remoteFailure: LeoPresenceError.unsupported)
        failing.controller.start()
        await failing.connect([.local, failing.mars])
        await failing.advance(60)
        #expect(await failing.local.calls == ["put", "put"])
        #expect(await failing.remote.calls == ["put", "put"])
    }

    @Test func aDeleteWaitsForAPutStillInFlightOnTheSameHost() async {
        await local.holdPuts()
        controller.start()
        hosts.send([.local])
        // `settle()` would wait for the parked PUT; only let queued work run.
        await clock.settle()
        system.isScreenLocked = true
        system.fire(.locked)
        await clock.settle()
        #expect(await local.timeline == ["put:start"], "the DELETE overtook the PUT")
        await local.releasePuts()
        await settle()
        #expect(await local.timeline == ["put:start", "put:end", "delete"])
    }

    @Test func relinquishWithdrawsFromEveryHostAndStopsTheHeartbeat() async {
        controller.start()
        await connect([.local, mars])
        await controller.relinquish()
        #expect(await local.calls == ["put", "delete"])
        #expect(await remote.calls == ["put", "delete"])
        await advance(600)
        #expect(await local.calls == ["put", "delete"])
    }
}

struct LeoNotificationPermissionTests {
    private func permission(_ status: UNAuthorizationStatus, _ alert: UNNotificationSetting) -> LeoAlertPermission {
        LeoUserNotificationSettings.permission(status: status, alert: alert)
    }

    @Test func authorizedWithAlertsEnabledIsAllowed() {
        #expect(permission(.authorized, .enabled) == .allowed)
    }

    @Test func provisionalCountsAsAuthorized() {
        #expect(permission(.provisional, .enabled) == .allowed)
        #expect(permission(.provisional, .disabled) == .alertsOff)
    }

    @Test(arguments: [UNNotificationSetting.disabled, .notSupported])
    func authorizedWithoutAlertsIsAlertsOff(alert: UNNotificationSetting) {
        #expect(permission(.authorized, alert) == .alertsOff)
    }

    @Test func deniedIsNotAllowedWhateverTheAlertSetting() {
        #expect(permission(.denied, .enabled) == .notAllowed)
        #expect(permission(.denied, .disabled) == .notAllowed)
    }

    @Test func notDeterminedIsNotAsked() {
        #expect(permission(.notDetermined, .enabled) == .notAsked)
    }
}
