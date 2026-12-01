import AppKit
import Foundation
import Testing

@testable import Ghostty

@MainActor
struct LeoTipCenterDismissalTests {
    private final class MemoryStore: LeoTipStore {
        var dismissed: Set<LeoTipID> = []
        func markDismissed(_ id: LeoTipID) { dismissed.insert(id) }
        func reset() { dismissed = [] }
    }

    private final class FakePresenter: LeoTipPresenting {
        var shown: [LeoTipID] = []
        var dismissals: [() -> Void] = []
        var canShow = true
        func present(_ id: LeoTipID, from anchor: NSView, dismissed: @escaping () -> Void) -> Bool {
            shown.append(id)
            dismissals.append(dismissed)
            return canShow
        }
        var closed = 0
        func close() { closed += 1 }
    }

    private final class Flag { var isOpen = false }

    /// A real window hosting the anchor, so the center sees it on screen.
    private func anchorInWindow() -> (NSWindow, NSView) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        let anchor = NSView(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
        window.contentView?.addSubview(anchor)
        return (window, anchor)
    }

    @Test func aTipThatClosedBecauseSetupTookFocusIsNotDismissedAndComesBack() {
        let presenter = FakePresenter(), store = MemoryStore(), setup = Flag()
        let center = LeoTipCenter(presenter: presenter, store: store, isEnabled: true)
        center.isSetupOpen = { setup.isOpen }
        let (window, anchor) = anchorInWindow()
        defer { withExtendedLifetime(window) {} }

        center.anchorAppeared(.newAgent, view: anchor)
        #expect(presenter.shown == [.newAgent])

        // The setup window opens and the transient popover closes with it.
        setup.isOpen = true
        presenter.dismissals[0]()
        #expect(store.dismissed.isEmpty, "the person never dismissed it")
        #expect(presenter.shown == [.newAgent], "nothing shows while setup is open")

        setup.isOpen = false
        center.refresh()
        #expect(presenter.shown == [.newAgent, .newAgent])
    }

    @Test func aTipTheyCloseThemselvesIsDismissedAndTheNextOneShows() {
        let presenter = FakePresenter(), store = MemoryStore()
        let center = LeoTipCenter(presenter: presenter, store: store, isEnabled: true)
        let (window, anchor) = anchorInWindow()
        defer { withExtendedLifetime(window) {} }
        center.anchorAppeared(.newAgent, view: anchor)
        center.anchorAppeared(.drawer, view: anchor)

        presenter.dismissals[0]()
        #expect(store.dismissed == [.newAgent])
        #expect(presenter.shown == [.newAgent, .drawer])
    }

    @Test func aTipWaitsWhileItsAnchorIsHiddenAndShowsWhenItReappears() {
        let presenter = FakePresenter(), store = MemoryStore()
        let center = LeoTipCenter(presenter: presenter, store: store, isEnabled: true)
        let (window, anchor) = anchorInWindow()
        defer { withExtendedLifetime(window) {} }
        // A collapsed sidebar hides an ancestor of the anchor, not the anchor itself.
        let sidebar = NSView(frame: window.contentView?.bounds ?? .zero)
        window.contentView?.addSubview(sidebar)
        sidebar.addSubview(anchor)
        sidebar.isHidden = true

        center.anchorAppeared(.newAgent, view: anchor)
        #expect(presenter.shown.isEmpty, "a popover on a hidden anchor never appears, and the tip would be lost")

        sidebar.isHidden = false
        center.anchorAppeared(.newAgent, view: anchor)
        #expect(presenter.shown == [.newAgent])
        #expect(store.dismissed.isEmpty)
    }

    @Test func aTipWithdrawsWhenItsAnchorHidesAndComesBackWithIt() {
        let presenter = FakePresenter(), store = MemoryStore()
        let center = LeoTipCenter(presenter: presenter, store: store, isEnabled: true)
        let (window, anchor) = anchorInWindow()
        defer { withExtendedLifetime(window) {} }
        center.anchorAppeared(.newAgent, view: anchor)
        #expect(presenter.shown == [.newAgent])

        anchor.isHidden = true
        center.anchorDisappeared(.newAgent, view: anchor)
        #expect(presenter.closed == 1)
        #expect(store.dismissed.isEmpty, "hiding the sidebar is not a dismissal")

        anchor.isHidden = false
        center.anchorAppeared(.newAgent, view: anchor)
        #expect(presenter.shown == [.newAgent, .newAgent])
    }

    @Test func aHiddenAnchorDoesNotHoldUpTheTipsBehindIt() {
        let presenter = FakePresenter(), store = MemoryStore()
        let center = LeoTipCenter(presenter: presenter, store: store, isEnabled: true)
        let (window, hidden) = anchorInWindow()
        defer { withExtendedLifetime(window) {} }
        let visible = NSView(frame: NSRect(x: 30, y: 0, width: 20, height: 20))
        window.contentView?.addSubview(visible)
        hidden.isHidden = true

        center.anchorAppeared(.newAgent, view: hidden)
        center.anchorAppeared(.drawer, view: visible)
        #expect(presenter.shown == [.drawer])
    }

    @Test func aTipWaitsForItsAnchorToBeLaidOut() {
        let presenter = FakePresenter()
        let center = LeoTipCenter(presenter: presenter, store: MemoryStore(), isEnabled: true)
        let (window, anchor) = anchorInWindow()
        defer { withExtendedLifetime(window) {} }
        anchor.frame = .zero

        center.anchorAppeared(.newAgent, view: anchor)
        #expect(presenter.shown.isEmpty)

        anchor.frame = NSRect(x: 0, y: 0, width: 20, height: 20)
        center.anchorAppeared(.newAgent, view: anchor)
        #expect(presenter.shown == [.newAgent])
    }

    @Test func aTipThatNeverAppearedIsWithdrawnSoItDoesNotBlockTheNextOne() {
        let presenter = FakePresenter(), store = MemoryStore()
        let center = LeoTipCenter(presenter: presenter, store: store, isEnabled: true)
        let (window, anchor) = anchorInWindow()
        defer { withExtendedLifetime(window) {} }
        presenter.canShow = false

        center.anchorAppeared(.newAgent, view: anchor)
        #expect(presenter.shown == [.newAgent])
        #expect(store.dismissed.isEmpty, "a tip nobody saw is not dismissed")

        presenter.canShow = true
        center.refresh()
        #expect(presenter.shown == [.newAgent, .newAgent], "the failed show must not leave a tip holding the slot")
    }

    @Test func anotherWindowsAnchorLeavingLeavesThisWindowsTipAlone() {
        let presenter = FakePresenter()
        let center = LeoTipCenter(presenter: presenter, store: MemoryStore(), isEnabled: true)
        let (windowA, anchorA) = anchorInWindow()
        let (windowB, anchorB) = anchorInWindow()
        defer { withExtendedLifetime((windowA, windowB)) {} }
        // The same tip is anchored in every window; window B's copy is hidden, so it never registers.
        anchorB.isHidden = true
        center.anchorAppeared(.newAgent, view: anchorA)
        center.anchorAppeared(.newAgent, view: anchorB)
        #expect(presenter.shown == [.newAgent])

        center.anchorDisappeared(.newAgent, view: anchorB)
        #expect(presenter.closed == 0, "window B closing must not withdraw the tip shown in window A")

        center.anchorDisappeared(.newAgent, view: anchorA)
        #expect(presenter.closed == 1)
    }
}
