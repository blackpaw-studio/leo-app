import Foundation
import Testing

@testable import LeoKit

/// B-262 / B-496: which control verbs an agent may use.
struct LeoAgentControlAvailabilityTests {
    private static let control = LeoDaemonFeatures(["agent_control"])

    private static func availability(
        _ status: LeoAgentStatus? = .running, features: LeoDaemonFeatures = control, isDenied: Bool = false,
        activity: LeoActivity = .working, isMoved: Bool = false, inFlight: LeoControlVerb? = nil
    ) -> LeoAgentControlAvailability {
        LeoAgentControlAvailability(
            features: features, isDenied: isDenied, status: status, activity: activity, isMoved: isMoved, inFlight: inFlight
        )
    }

    private static func all(_ a: LeoAgentControlAvailability) -> [Bool] { [a.canInterrupt, a.canCompact, a.canClear] }

    @Test func requiresAgentControlFeature() {
        #expect(Self.all(Self.availability(features: LeoDaemonFeatures(["bridge_turns"]))) == [false, false, false])
    }

    @Test func noAgentOffersNothing() {
        #expect(Self.all(Self.availability(nil)) == [false, false, false])
    }

    @Test func runningEnablesAllThree() {
        #expect(Self.all(Self.availability()) == [true, true, true])
    }

    @Test(arguments: [LeoAgentStatus.stopped, .starting, .restoring, .unknown("weird")])
    func notRunningDisablesAll(status: LeoAgentStatus) {
        #expect(Self.all(Self.availability(status)) == [false, false, false])
    }

    @Test func aMovedAgentAllowsNothing() {
        #expect(Self.all(Self.availability(.stopped, isMoved: true)) == [false, false, false])
        #expect(Self.all(Self.availability(.running, isMoved: true)) == [false, false, false])
    }

    @Test func aDeniedTokenDisablesAll() {
        #expect(Self.all(Self.availability(isDenied: true)) == [false, false, false])
    }

    @Test func idleAgentCannotBeInterruptedButStillCompactsAndClears() {
        let availability = Self.availability(activity: .idle)
        #expect(!availability.canInterrupt)
        #expect([availability.canCompact, availability.canClear] == [true, true])
    }

    @Test(arguments: [LeoActivity.working, .unknown])
    func workingOrUnknownActivityAllowsInterrupt(activity: LeoActivity) {
        #expect(Self.availability(activity: activity).canInterrupt)
    }

    @Test func inFlightActionDisablesTheRest() {
        #expect(Self.all(Self.availability(inFlight: .compact)) == [false, false, false])
        #expect(!Self.availability(inFlight: .message).canMessage)
    }

    @Test func messagingFollowsTheSameGateAsCompact() {
        #expect(Self.availability().canMessage)
        #expect(Self.availability(activity: .idle).canMessage)
        #expect(!Self.availability(.stopped).canMessage)
        #expect(!Self.availability(isDenied: true).canMessage)
        #expect(!Self.availability(isMoved: true).canMessage)
        #expect(!Self.availability(features: LeoDaemonFeatures([])).canMessage)
    }

    @Test func everyControlVerbHasACompletionNotice() {
        for verb in LeoControlVerb.allCases { #expect(!LeoControlCopy.completedNotice(verb).isEmpty) }
    }
}
