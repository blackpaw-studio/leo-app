import AppKit
import Testing

@testable import Ghostty

/// A press on an agent row is a click until it moves the threshold away, then
/// a drag, once; presses that open the context menu, or land off the row,
/// never drag.
struct LeoAgentDragGestureTests {
    private let start = CGPoint(x: 100, y: 40)
    private let threshold = LeoAgentDragGesture.dragThreshold

    private func pressed(
        button: LeoAgentDragGesture.Button = .primary, modifiers: NSEvent.ModifierFlags = [], isOnRow: Bool = true
    ) -> LeoAgentDragGesture {
        var gesture = LeoAgentDragGesture()
        gesture.down(at: start, button: button, modifiers: modifiers, isOnRow: isOnRow)
        return gesture
    }

    @Test func movementUnderTheThresholdStaysAClick() {
        var gesture = pressed()

        #expect(gesture.moved(to: CGPoint(x: start.x + threshold - 1, y: start.y)) == .none)
        #expect(gesture.moved(to: CGPoint(x: start.x, y: start.y - (threshold - 1))) == .none)
    }

    @Test func crossingTheThresholdStartsTheDragOnce() {
        var gesture = pressed()

        #expect(gesture.moved(to: CGPoint(x: start.x + threshold, y: start.y)) == .beginDrag)
        #expect(gesture.moved(to: CGPoint(x: start.x + threshold * 3, y: start.y)) == .none)
    }

    @Test func theThresholdIsADistanceFromTheDownPoint() {
        var gesture = pressed()
        let diagonal = threshold / 2 + 1

        #expect(gesture.moved(to: CGPoint(x: start.x + diagonal, y: start.y + diagonal)) == .beginDrag)
    }

    @Test func controlClickAndRightClickNeverDrag() {
        var control = pressed(modifiers: .control)
        var right = pressed(button: .secondary)

        #expect(control.moved(to: CGPoint(x: start.x + 50, y: start.y)) == .none)
        #expect(right.moved(to: CGPoint(x: start.x + 50, y: start.y)) == .none)
    }

    @Test func otherModifiersStillDrag() {
        var gesture = pressed(modifiers: [.command, .option])

        #expect(gesture.moved(to: CGPoint(x: start.x + 50, y: start.y)) == .beginDrag)
    }

    @Test func aPressOffTheRowNeverDrags() {
        var gesture = pressed(isOnRow: false)

        #expect(gesture.moved(to: CGPoint(x: start.x + 50, y: start.y)) == .none)
    }

    @Test func aReleaseEndsThePressAndTheNextOneDragsAgain() {
        var gesture = pressed()
        gesture.up()
        #expect(gesture.moved(to: CGPoint(x: start.x + 50, y: start.y)) == .none, "no press is held")

        for _ in 0..<4 {
            gesture.down(at: start, button: .primary, modifiers: [], isOnRow: true)
            #expect(gesture.moved(to: CGPoint(x: start.x + 50, y: start.y)) == .beginDrag)
            gesture.up()
        }
    }
}
