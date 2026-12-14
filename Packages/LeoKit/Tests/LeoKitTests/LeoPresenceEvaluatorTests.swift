import Foundation
import Testing

@testable import LeoKit

@Suite("LeoPresence evaluator")
struct LeoPresenceEvaluatorTests {
    private func inputs(
        toggle: Bool = true, locked: Bool = false, asleep: Bool = false, idle: TimeInterval = 0
    ) -> LeoPresenceInputs {
        LeoPresenceInputs(isToggleOn: toggle, isScreenLocked: locked, isAsleep: asleep, idleSeconds: idle)
    }

    @Test("present only when toggle on, unlocked, awake and recently active")
    func presentRequiresAllConditions() {
        for toggle in [true, false] {
            for locked in [true, false] {
                for asleep in [true, false] {
                    for idle in [0.0, 119.9, 120.0, 500.0] {
                        let expected = toggle && !locked && !asleep && idle < 120
                        let value = inputs(toggle: toggle, locked: locked, asleep: asleep, idle: idle)
                        #expect(LeoPresence.isPresent(value) == expected, "\(value)")
                    }
                }
            }
        }
    }

    @Test("idle of exactly the threshold is not present")
    func thresholdIsExclusive() {
        #expect(!LeoPresence.isPresent(inputs(idle: LeoPresencePolicy.idleThreshold)))
    }

    @Test("while present the next check is when idle would reach the threshold")
    func nextCheckWhilePresent() {
        #expect(LeoPresence.nextCheck(inputs: inputs(idle: 30)) == 90)
    }

    @Test("while idle the next check is the poll interval")
    func nextCheckWhileIdle() {
        #expect(LeoPresence.nextCheck(inputs: inputs(idle: 300)) == LeoPresencePolicy.idlePollInterval)
    }

    @Test("toggle off, locked or asleep are event driven: no scheduled check",
          arguments: [(false, false, false), (true, true, false), (true, false, true)])
    func eventDrivenStatesHaveNoCheck(state: (Bool, Bool, Bool)) {
        let value = inputs(toggle: state.0, locked: state.1, asleep: state.2, idle: 10)
        #expect(LeoPresence.nextCheck(inputs: value) == nil)
    }
}
