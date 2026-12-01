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
        func present(_ id: LeoTipID, from anchor: NSView, dismissed: @escaping () -> Void) {
            shown.append(id)
            dismissals.append(dismissed)
        }
        func close() {}
    }

    private final class Flag { var isOpen = false }

    /// A real window hosting the anchor, so the center sees it on screen.
    private func anchorInWindow() -> (NSWindow, NSView) {
        let window = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 200, height: 100), styleMask: [], backing: .buffered, defer: true)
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
}
