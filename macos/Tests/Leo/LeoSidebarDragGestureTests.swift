import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// A plain press on an agent row belongs to the row: it is a click until it
/// moves the threshold away, then a drag, once. Presses that open the context
/// menu, or land off the row, stay the list's.
struct LeoSidebarDragGestureTests {
    private let start = CGPoint(x: 100, y: 40)
    private let threshold = LeoSidebarDragGesture.dragThreshold
    private var far: CGPoint { CGPoint(x: start.x + 50, y: start.y) }

    private func pressed(
        button: LeoSidebarDragGesture.Button = .primary, modifiers: NSEvent.ModifierFlags = [], isOnRow: Bool = true
    ) -> (gesture: LeoSidebarDragGesture, owns: Bool) {
        var gesture = LeoSidebarDragGesture()
        let owns = gesture.down(at: start, button: button, modifiers: modifiers, isOnRow: isOnRow)
        return (gesture, owns)
    }

    // MARK: Whose press

    @Test func aPlainPressOnTheRowIsTheRowsFromDownToUp() {
        var (gesture, owns) = pressed()
        #expect(owns)
        #expect(gesture.ownsPress)
        _ = gesture.up(isOnRow: true, modifiers: [], clickCount: 1)
        #expect(!gesture.ownsPress)
    }

    @Test func controlClickRightClickAndPressesOffTheRowStayTheLists() {
        var control = pressed(modifiers: .control)
        var right = pressed(button: .secondary)
        var off = pressed(isOnRow: false)

        for gesture in [control, right, off] { #expect(!gesture.owns) }
        #expect(control.gesture.moved(to: far) == .none)
        #expect(right.gesture.moved(to: far) == .none)
        #expect(off.gesture.moved(to: far) == .none)
        #expect(control.gesture.up(isOnRow: true, modifiers: .control, clickCount: 1) == .none)
        #expect(off.gesture.up(isOnRow: true, modifiers: [], clickCount: 1) == .none)
    }

    // MARK: Drag

    @Test func movementUnderTheThresholdStaysAClick() {
        var gesture = pressed().gesture

        #expect(gesture.moved(to: CGPoint(x: start.x + threshold - 1, y: start.y)) == .none)
        #expect(gesture.moved(to: CGPoint(x: start.x, y: start.y - (threshold - 1))) == .none)
        #expect(gesture.up(isOnRow: true, modifiers: [], clickCount: 1) == .click(.init(modifiers: [], count: 1)))
    }

    @Test func crossingTheThresholdStartsTheDragOnceAndItsReleaseIsNoClick() {
        var gesture = pressed().gesture

        #expect(gesture.moved(to: CGPoint(x: start.x + threshold, y: start.y)) == .beginDrag)
        #expect(gesture.moved(to: CGPoint(x: start.x + threshold * 3, y: start.y)) == .none)
        #expect(gesture.up(isOnRow: true, modifiers: [], clickCount: 1) == .none)
    }

    @Test func theThresholdIsADistanceFromTheDownPoint() {
        var gesture = pressed().gesture
        let diagonal = threshold / 2 + 1

        #expect(gesture.moved(to: CGPoint(x: start.x + diagonal, y: start.y + diagonal)) == .beginDrag)
    }

    @Test func modifiedPressesStillDrag() {
        var gesture = pressed(modifiers: [.command, .option]).gesture

        #expect(gesture.moved(to: far) == .beginDrag)
    }

    // MARK: Click

    @Test func aReleaseOnTheRowIsAClickWithTheReleasesCountAndModifiers() {
        var single = pressed().gesture
        var double = pressed().gesture
        var command = pressed(modifiers: .command).gesture
        var shift = pressed(modifiers: .shift).gesture

        #expect(single.up(isOnRow: true, modifiers: [], clickCount: 1) == .click(.init(modifiers: [], count: 1)))
        #expect(double.up(isOnRow: true, modifiers: [], clickCount: 2) == .click(.init(modifiers: [], count: 2)))
        #expect(command.up(isOnRow: true, modifiers: .command, clickCount: 1) == .click(.init(modifiers: .command, count: 1)))
        #expect(shift.up(isOnRow: true, modifiers: .shift, clickCount: 1) == .click(.init(modifiers: .shift, count: 1)))
    }

    @Test func aReleaseOffTheRowIsNoClick() {
        var gesture = pressed().gesture

        #expect(gesture.up(isOnRow: false, modifiers: [], clickCount: 1) == .none)
    }

    @Test func aDoubleClickIsTwoPressesEachDispatchedOnRelease() {
        var gesture = LeoSidebarDragGesture()
        var clicks: [LeoSidebarDragGesture.Output] = []

        for count in 1...2 {
            let owns = gesture.down(at: start, button: .primary, modifiers: [], isOnRow: true)
            #expect(owns)
            clicks.append(gesture.up(isOnRow: true, modifiers: [], clickCount: count))
        }

        #expect(clicks == [.click(.init(modifiers: [], count: 1)), .click(.init(modifiers: [], count: 2))])
    }

    @Test func theEndOfItsDragLetsGoOfThePressButNotOfANewerOne() {
        var dragged = pressed().gesture
        _ = dragged.moved(to: far)
        dragged.dragEnded()
        #expect(!dragged.ownsPress)

        var newer = pressed().gesture
        newer.dragEnded()
        #expect(newer.ownsPress, "a press that hasn't dragged is still held")
    }

    @Test func aNewPressStartsOverAfterADragWhoseReleaseNeverCame() {
        var gesture = pressed().gesture
        #expect(gesture.moved(to: far) == .beginDrag)

        // The drag session took the release; the next press is its own.
        for _ in 0..<4 {
            let owns = gesture.down(at: start, button: .primary, modifiers: [], isOnRow: true)
            let moved = gesture.moved(to: far)
            #expect(owns)
            #expect(moved == .beginDrag)
        }
        let owns = gesture.down(at: start, button: .primary, modifiers: [], isOnRow: true)
        let released = gesture.up(isOnRow: true, modifiers: [], clickCount: 1)
        #expect(owns)
        #expect(released == .click(.init(modifiers: [], count: 1)))
    }

    // MARK: Whose handle

    @Test func theInnermostHandleUnderThePressTakesIt() {
        let header = CGRect(x: 0, y: 0, width: 200, height: 40)
        let title = CGRect(x: 0, y: 0, width: 80, height: 20)

        #expect(LeoSidebarDragGesture.innermost([header, title], frame: { $0 }) == title)
        #expect(LeoSidebarDragGesture.innermost([title, header], frame: { $0 }) == title)
        #expect(LeoSidebarDragGesture.innermost([header], frame: { $0 }) == header)
        #expect(LeoSidebarDragGesture.innermost([CGRect](), frame: { $0 }) == nil)
    }
}

/// What each kind of drag puts on the drag pasteboard: only its own drop
/// targets read it.
struct LeoSidebarDragItemTests {
    @Test func eachDragCarriesItsOwnType() {
        let host = LeoHostID.local
        #expect(LeoSidebarDragItem.item(.agent(LeoAgentRow.ID(host: host, name: "a"))).type == .leoSidebarAgent)
        #expect(LeoSidebarDragItem.item(.section(host: host, id: "s")).type == .leoSidebarUserSection)
        #expect(LeoSidebarDragItem.section(key: LeoSidebarSectionOrder.terminals).type == .leoSidebarSection)
    }
}
