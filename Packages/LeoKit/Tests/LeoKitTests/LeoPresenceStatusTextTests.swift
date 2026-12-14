import Testing

@testable import LeoKit

struct LeoPresenceStatusTextTests {
    private let dionysus = LeoHostID.remote("Dionysus")
    private let laptop = LeoHostID.remote("Laptop")

    private func status(
        on: Bool = true, permission: LeoAlertPermission = .allowed, away: Bool = false,
        connected: [LeoHostID]? = nil, claimed: Set<LeoHostID> = [], unsupported: Set<LeoHostID> = []
    ) -> LeoPresenceStatus {
        LeoPresenceStatus(
            isToggleOn: on, permission: permission, isAway: away, connected: connected ?? [.local, dionysus],
            claimed: claimed, unsupported: unsupported)
    }

    // MARK: Headline, one test per reason

    @Test func offWinsOverEverything() {
        let s = status(on: false, permission: .notAllowed, away: true, unsupported: [.local, dionysus])
        #expect(LeoPresenceStatusText.headline(s) == "Not held: Mac alerts are off")
    }

    @Test(arguments: [LeoAlertPermission.notAllowed, .notAsked, .alertsOff])
    func missingPermissionComesNext(permission: LeoAlertPermission) {
        let s = status(permission: permission, away: true, unsupported: [.local, dionysus])
        #expect(LeoPresenceStatusText.headline(s) == "Not held: macOS isn't allowing Leo's notifications")
    }

    @Test func noSupportingMachineComesThird() {
        let s = status(away: true, unsupported: [.local, dionysus])
        #expect(LeoPresenceStatusText.headline(s) == "Not held: no machine supports it yet (needs leo 0.97.0)")
    }

    @Test func noConnectedMachineSaysSoInsteadOfBlamingTheDaemonVersion() {
        let s = status(connected: [])
        #expect(LeoPresenceStatusText.headline(s) == "Not held: no machine connected")
    }

    @Test func noMachineConnectedRanksAfterPermissionAndBeforeNoSupport() {
        #expect(LeoPresenceStatusText.reason(status(on: false, connected: [])) == .alertsOff)
        #expect(LeoPresenceStatusText.reason(status(permission: .notAllowed, connected: [])) == .permissionMissing)
        #expect(LeoPresenceStatusText.reason(status(away: true, connected: [])) == .noMachineConnected)
    }

    @Test func awayPausesHolding() {
        let s = status(away: true, unsupported: [.local])
        #expect(LeoPresenceStatusText.headline(s) == "Paused: you're away (idle, locked, or asleep)")
    }

    @Test func presentWithASupportingMachineIsHeld() {
        let s = status(claimed: [dionysus], unsupported: [.local])
        #expect(LeoPresenceStatusText.headline(s) == "Held while you're at this Mac")
    }

    @Test func reasonFollowsTheSameOrderAsTheHeadline() {
        #expect(LeoPresenceStatusText.reason(status(on: false)) == .alertsOff)
        #expect(LeoPresenceStatusText.reason(status(permission: .notAllowed)) == .permissionMissing)
        #expect(LeoPresenceStatusText.reason(status(unsupported: [.local, dionysus])) == .noSupportingMachine)
        #expect(LeoPresenceStatusText.reason(status(away: true)) == .away)
        #expect(LeoPresenceStatusText.reason(status()) == .held)
    }

    // MARK: Per-host rows

    @Test func rowsSayHoldingReadyOrTooOld() {
        let s = status(connected: [laptop, dionysus, .local], claimed: [dionysus], unsupported: [laptop])
        let rows = LeoPresenceStatusText.hostRows(s)
        #expect(rows.map(\.name) == ["This Mac", "Dionysus", "Laptop"])
        #expect(rows.map(\.state) == [.ready, .holding, .daemonTooOld])
    }

    @Test func rowTextMatchesTheMockup() {
        #expect(LeoPresenceStatusText.text(for: .holding) == "holding")
        #expect(LeoPresenceStatusText.text(for: .ready) == "ready")
        #expect(LeoPresenceStatusText.text(for: .daemonTooOld) == "daemon too old, run `leo update`")
    }

    @Test func unsupportedBeatsClaimedWhenBothAreSet() {
        let s = status(connected: [dionysus], claimed: [dionysus], unsupported: [dionysus])
        #expect(LeoPresenceStatusText.hostRows(s).map(\.state) == [.daemonTooOld])
    }

    // MARK: Permission row

    @Test func permissionTextCoversEveryCase() {
        #expect(LeoPresenceStatusText.permissionText(.allowed) == "Allowed")
        #expect(LeoPresenceStatusText.permissionText(.notAllowed) == "Not allowed")
        #expect(LeoPresenceStatusText.permissionText(.notAsked) == "Not asked yet")
        #expect(LeoPresenceStatusText.permissionText(.alertsOff) == "Alerts turned off in System Settings")
    }

    @Test func settingsButtonOnlyWhereSystemSettingsCanFixIt() {
        #expect(LeoPresenceStatusText.showsOpenSettings(.notAllowed))
        #expect(LeoPresenceStatusText.showsOpenSettings(.alertsOff))
        #expect(!LeoPresenceStatusText.showsOpenSettings(.allowed))
        #expect(!LeoPresenceStatusText.showsOpenSettings(.notAsked))
    }
}
