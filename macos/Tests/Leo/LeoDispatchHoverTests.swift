import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The popover's timing rules, with time advanced by hand.
struct LeoDispatchHoverTests {
    private let a = LeoAgentRow.ID(host: .local, name: "a")
    private let b = LeoAgentRow.ID(host: .local, name: "b")
    /// The popover sits to the right of the agents.
    private let popover = CGRect(x: 100, y: 0, width: 200, height: 200)
    private let onA = CGPoint(x: 40, y: 40)
    private let onB = CGPoint(x: 40, y: 90)
    private let inPopover = CGPoint(x: 150, y: 50)
    private let away = CGPoint(x: 40, y: 150)

    /// A machine and its clock.
    private struct Run {
        var hover = LeoDispatchHover()
        var now = ContinuousClock.now

        mutating func send(_ input: LeoDispatchHover.Input) -> LeoDispatchHover.Effect? { hover.handle(input, at: now) }
        mutating func wait(_ duration: Duration) { now += duration }
    }

    private func pointer(_ region: LeoDispatchHover.Region, _ point: CGPoint) -> LeoDispatchHover.Input {
        .pointer(region, point, popover: popover)
    }

    /// Resting on a long enough to open it.
    private func openOnA() -> Run {
        var run = Run()
        _ = run.send(pointer(.agent(a), onA))
        run.wait(LeoDispatchHover.rest)
        _ = run.send(.tick(.agent(a), onA))
        return run
    }

    /// Open, then left toward nothing.
    private func closingFromA() -> Run {
        var run = openOnA()
        _ = run.send(pointer(.elsewhere, away))
        return run
    }

    @Test func restingOnAnAgentOpensItAfterTheRest() {
        var run = Run()
        #expect(run.send(pointer(.agent(a), onA)) == nil)
        #expect(run.hover.deadline == run.now + LeoDispatchHover.rest)
        run.wait(LeoDispatchHover.rest - .milliseconds(1))
        #expect(run.send(.tick(.agent(a), onA)) == nil, "a tick before the deadline does nothing")
        run.wait(.milliseconds(1))
        #expect(run.send(.tick(.agent(a), onA)) == .open(a, byKeyboard: false))
        #expect(run.hover.deadline == nil)
    }

    @Test func driftingWithinTheSlopKeepsTheWait() {
        var run = Run()
        _ = run.send(pointer(.agent(a), onA))
        let deadline = run.hover.deadline
        run.wait(.milliseconds(100))
        _ = run.send(pointer(.agent(a), CGPoint(x: onA.x + LeoDispatchHover.slop, y: onA.y)))
        #expect(run.hover.deadline == deadline)
    }

    @Test func movingPastTheSlopRestartsTheWait() {
        var run = Run()
        _ = run.send(pointer(.agent(a), onA))
        run.wait(.milliseconds(100))
        _ = run.send(pointer(.agent(a), CGPoint(x: onA.x + LeoDispatchHover.slop + 1, y: onA.y)))
        #expect(run.hover.deadline == run.now + LeoDispatchHover.rest)
    }

    @Test func crossingToAnotherAgentRestartsTheWaitForThatOne() {
        var run = Run()
        _ = run.send(pointer(.agent(a), onA))
        run.wait(.milliseconds(400))
        _ = run.send(pointer(.agent(b), onB))
        run.wait(LeoDispatchHover.rest)
        #expect(run.send(.tick(.agent(b), onB)) == .open(b, byKeyboard: false))
    }

    @Test func leavingWhileRestingOpensNothing() {
        var run = Run()
        _ = run.send(pointer(.agent(a), onA))
        _ = run.send(pointer(.elsewhere, away))
        #expect(run.hover.deadline == nil)
        #expect(run.hover.state == .idle(muted: nil))
    }

    @Test func aDueTickOffTheAgentCountsAsAMove() {
        var run = Run()
        _ = run.send(pointer(.agent(a), onA))
        run.wait(LeoDispatchHover.rest)
        #expect(run.send(.tick(.agent(b), onB)) == nil)
        #expect(run.hover.deadline == run.now + LeoDispatchHover.rest)
    }

    @Test func aPressWhileRestingCancelsAndMutesTheAgentUntilThePointerLeaves() {
        var run = Run()
        _ = run.send(pointer(.agent(a), onA))
        #expect(run.send(.dismiss) == nil)
        #expect(run.hover.deadline == nil)
        _ = run.send(pointer(.agent(a), CGPoint(x: onA.x + 1, y: onA.y)))
        #expect(run.hover.deadline == nil, "a twitch doesn't reopen it")
        _ = run.send(pointer(.elsewhere, away))
        _ = run.send(pointer(.agent(a), onA))
        #expect(run.hover.deadline != nil)
    }

    @Test func leavingAMutedAgentForAnotherRestsOnThatOne() {
        var run = openOnA()
        _ = run.send(.dismiss)
        _ = run.send(pointer(.agent(b), onB))
        #expect(run.hover.deadline == run.now + LeoDispatchHover.rest)
    }

    @Test func dismissingWithThePointerElsewhereMutesNothing() {
        var run = openOnA()
        _ = run.send(pointer(.popover, inPopover))
        #expect(run.send(.dismiss) == .close)
        _ = run.send(pointer(.agent(a), onA))
        #expect(run.hover.deadline != nil)
    }

    @Test func anOpenPopoverStaysWhileThePointerIsOnTheAgentOrInIt() {
        var run = openOnA()
        _ = run.send(pointer(.agent(a), CGPoint(x: onA.x + 10, y: onA.y)))
        _ = run.send(pointer(.popover, inPopover))
        #expect(run.hover.deadline == nil)
        #expect(run.hover.openAgent == a)
    }

    @Test(arguments: [false, true]) func leavingStartsTheLeaveTimer(forAnotherAgent: Bool) {
        var run = openOnA()
        #expect(run.send(forAnotherAgent ? pointer(.agent(b), onB) : pointer(.elsewhere, away)) == nil)
        #expect(run.hover.deadline == run.now + LeoDispatchHover.leave)
        run.wait(LeoDispatchHover.leave)
        let region: LeoDispatchHover.Region = forAnotherAgent ? .agent(b) : .elsewhere
        #expect(run.send(.tick(region, forAnotherAgent ? onB : away)) == .close)
        #expect(run.hover.openAgent == nil)
        #expect(run.hover.deadline == (forAnotherAgent ? run.now + LeoDispatchHover.rest : nil))
    }

    @Test func aKeyboardPopoverIgnoresThePointerUntilItEnters() {
        var run = Run()
        #expect(run.send(.show(a, at: .zero)) == .open(a, byKeyboard: true))
        _ = run.send(pointer(.elsewhere, away))
        _ = run.send(pointer(.agent(b), onB))
        #expect(run.hover.deadline == nil)
        #expect(run.hover.state == .open(a, byKeyboard: true))
        _ = run.send(pointer(.popover, inPopover))
        #expect(run.hover.state == .open(a, byKeyboard: false))
    }

    @Test(arguments: [true, false]) func comingBackKeepsItOpen(toThePopover: Bool) {
        var run = closingFromA()
        _ = run.send(toThePopover ? pointer(.popover, inPopover) : pointer(.agent(a), onA))
        #expect(run.hover.state == .open(a, byKeyboard: false))
        #expect(run.hover.deadline == nil)
    }

    @Test func headingTowardThePopoverRestartsTheLeaveTimer() {
        var run = closingFromA()
        run.wait(.milliseconds(200))
        _ = run.send(pointer(.elsewhere, CGPoint(x: away.x + 20, y: away.y - 20)))
        #expect(run.hover.deadline == run.now + LeoDispatchHover.leave)
    }

    @Test func anyOtherMoveLeavesTheTimerRunning() {
        var run = closingFromA()
        let deadline = run.hover.deadline
        run.wait(.milliseconds(200))
        _ = run.send(pointer(.elsewhere, CGPoint(x: away.x - 20, y: away.y)))
        #expect(run.hover.deadline == deadline)
    }

    @Test func jitterSaysNothingAboutTheHeading() {
        var run = closingFromA()
        let deadline = run.hover.deadline
        run.wait(.milliseconds(200))
        _ = run.send(pointer(.elsewhere, CGPoint(x: away.x + LeoDispatchHover.minHeading / 2, y: away.y)))
        #expect(run.hover.deadline == deadline)
    }

    @Test func dismissClosesAnOpenOrClosingPopover() {
        var open = openOnA()
        #expect(open.send(.dismiss) == .close)
        #expect(open.hover.state == .idle(muted: a))
        var closing = closingFromA()
        #expect(closing.send(.dismiss) == .close)
        #expect(closing.hover.deadline == nil)
    }

    @Test func losingTheAgentClosesWhatIsOpenAndCancelsAWait() {
        var open = openOnA()
        #expect(open.send(.lost) == .close)
        #expect(open.hover.state == .idle(muted: nil))
        var resting = Run()
        _ = resting.send(pointer(.agent(a), onA))
        #expect(resting.send(.lost) == nil)
        #expect(resting.hover.deadline == nil)
    }

    /// A scroll or a re-sort can put another agent under a pointer nobody moved.
    @Test(arguments: [LeoDispatchHover.Input.dismiss, .lost])
    func nothingOpensUnderAStillPointerAfterAClose(cause: LeoDispatchHover.Input) {
        var run = openOnA()
        #expect(run.send(cause) == .close)
        _ = run.send(pointer(.agent(b), onA))
        #expect(run.hover.deadline == nil)
        _ = run.send(pointer(.agent(b), onB))
        #expect(run.hover.restingAgent == b, "moving the pointer brings hover back")
    }

    @Test func showingAnotherAgentReplacesTheOpenOne() {
        var run = openOnA()
        #expect(run.send(.show(b, at: .zero)) == .open(b, byKeyboard: true))
        #expect(run.hover.openAgent == b)
    }
}
