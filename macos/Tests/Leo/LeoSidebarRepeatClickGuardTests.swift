import Testing

@testable import Ghostty
@testable import LeoKit

/// A repeat click (clickCount > 1) belongs to the row the previous press was
/// on. When the first click changed what's listed, the list shifts under the
/// pointer and the second press lands on another row: that release is no click.
struct LeoSidebarRepeatClickGuardTests {
    private func agent(_ name: String) -> LeoSidebarDragItem { .item(.agent(LeoAgentRow.ID(host: .local, name: name))) }

    private func press(_ guardian: inout LeoSidebarRepeatClickGuard, on item: LeoSidebarDragItem?) {
        guardian.pressed(on: item)
    }

    @Test func aDoubleClickOnOneRowIsAClick() {
        var guardian = LeoSidebarRepeatClickGuard()
        press(&guardian, on: agent("a"))
        #expect(!guardian.dropsRelease(clickCount: 1))
        press(&guardian, on: agent("a"))
        #expect(!guardian.dropsRelease(clickCount: 2))
    }

    @Test func aRepeatClickThatLandsOnAnotherRowIsDropped() {
        var guardian = LeoSidebarRepeatClickGuard()
        press(&guardian, on: agent("selected"))
        press(&guardian, on: agent("next"))
        #expect(guardian.dropsRelease(clickCount: 2))
    }

    @Test func aRepeatClickAfterAPressOffTheHandlesIsDropped() {
        // The "N stopped" row isn't a handle; the first click reveals agents under the pointer.
        var guardian = LeoSidebarRepeatClickGuard()
        press(&guardian, on: nil)
        press(&guardian, on: agent("revealed"))
        #expect(guardian.dropsRelease(clickCount: 2))
    }

    @Test func aSingleClickOnAnotherRowIsAlwaysAClick() {
        var guardian = LeoSidebarRepeatClickGuard()
        press(&guardian, on: agent("a"))
        press(&guardian, on: agent("b"))
        #expect(!guardian.dropsRelease(clickCount: 1))
    }

    @Test func aTripleClickIsJudgedAgainstItsOwnPreviousPress() {
        var guardian = LeoSidebarRepeatClickGuard()
        press(&guardian, on: agent("a"))
        press(&guardian, on: agent("b"))
        press(&guardian, on: agent("b"))
        #expect(!guardian.dropsRelease(clickCount: 3))
    }
}
