import AppKit
import Foundation
import Testing

@testable import Ghostty

@MainActor
struct LeoTipSchedulerTests {
    private final class MemoryStore: LeoTipStore {
        var dismissed: Set<LeoTipID> = []
        func markDismissed(_ id: LeoTipID) { dismissed.insert(id) }
        func reset() { dismissed = [] }
    }

    private func scheduler(setupOpen: Bool = false, store: MemoryStore? = nil) -> (LeoTipScheduler, MemoryStore, Box) {
        let store = store ?? MemoryStore()
        let box = Box(setupOpen)
        return (LeoTipScheduler(store: store, isSetupOpen: { box.value }), store, box)
    }

    private final class Box { var value: Bool; init(_ v: Bool) { value = v } }

    @Test func inboxTipWaitsForFirstAskNeverTwoTipsAtOnceAndSuppressedWhileSetupOpen() {
        let (s, _, setup) = scheduler(setupOpen: true)
        s.anchorAppeared(.inbox)
        s.anchorAppeared(.newAgent)
        #expect(s.next() == nil, "setup open suppresses everything")

        setup.value = false
        #expect(s.next() == .newAgent, "inbox is anchored but no ask yet")

        s.showing(.newAgent)
        s.eventOccurred(.firstAsk)
        #expect(s.next() == nil, "one tip at a time")

        s.dismissed(.newAgent)
        #expect(s.next() == .inbox)
    }

    @Test func aDismissedTipNeverReturnsUntilReset() {
        let (s, store, _) = scheduler()
        s.anchorAppeared(.drawer)
        s.showing(.drawer)
        s.dismissed(.drawer)
        #expect(s.next() == nil)
        #expect(store.dismissed == [.drawer])

        s.resetAll()
        #expect(s.next() == .drawer, "anchor is still on screen after a reset")
    }

    @Test func aTipNeedsItsAnchorOnScreen() {
        let (s, _, _) = scheduler()
        s.eventOccurred(.firstDispatch)
        #expect(s.next() == nil)
        s.anchorAppeared(.delegation)
        #expect(s.next() == .delegation)
        s.anchorDisappeared(.delegation)
        #expect(s.next() == nil)
    }

    @Test func tipsGoOutInCanonicalOrder() {
        let (s, _, _) = scheduler()
        for id in [LeoTipID.drawer, .brief, .newAgent] { s.anchorAppeared(id) }
        var order: [LeoTipID] = []
        while let id = s.next() { s.showing(id); s.dismissed(id); order.append(id) }
        #expect(order == [.newAgent, .brief, .drawer])
    }

    @Test func tipsDismissedInAnEarlierLaunchStayGone() {
        let store = MemoryStore()
        store.dismissed = [.newAgent]
        let (s, _, _) = scheduler(store: store)
        s.anchorAppeared(.newAgent)
        #expect(s.next() == nil)
    }

    @Test func aWithdrawnTipIsNotDismissedAndComesBack() {
        let (s, store, _) = scheduler()
        s.anchorAppeared(.newAgent)
        s.showing(.newAgent)
        s.withdrawn(.newAgent)
        #expect(store.dismissed.isEmpty)
        #expect(s.next() == .newAgent)
    }
}

@MainActor
struct LeoTipCenterTests {
    private final class FakePresenter: LeoTipPresenting {
        var visible: [LeoTipID] = []
        var closes = 0
        private var dismissals: [() -> Void] = []
        func present(_ id: LeoTipID, from anchor: NSView, dismissed: @escaping () -> Void) -> Bool {
            visible = [id]
            dismissals.append(dismissed)
            return true
        }
        func close() { closes += 1; visible = [] }
        func userDismisses() { visible = []; dismissals.removeLast()() }
    }

    private final class Store: LeoTipStore {
        var dismissed: Set<LeoTipID> = []
        func markDismissed(_ id: LeoTipID) { dismissed.insert(id) }
        func reset() { dismissed = [] }
    }

    private func make(enabled: Bool = true) -> (LeoTipCenter, FakePresenter, NSView) {
        let presenter = FakePresenter()
        let center = LeoTipCenter(presenter: presenter, store: Store(), isEnabled: enabled)
        let window = NSWindow(contentRect: .init(x: 0, y: 0, width: 100, height: 100), styleMask: [], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        // Sized like a real anchor: a tip never shows on an anchor with no size yet.
        let view = NSView(frame: NSRect(x: 0, y: 0, width: 20, height: 20))
        window.contentView?.addSubview(view)
        return (center, presenter, view)
    }

    @Test func aTipClosesWhenItsAnchorDisappears() {
        let (center, presenter, view) = make()
        center.anchorAppeared(.newAgent, view: view)
        #expect(presenter.visible == [.newAgent])
        center.anchorDisappeared(.newAgent, view: view)
        #expect(presenter.closes == 1)
        center.anchorAppeared(.newAgent, view: view)
        #expect(presenter.visible == [.newAgent], "withdrawn, not dismissed")
    }

    @Test func anotherAnchorLeavingLeavesTheVisibleTipAlone() {
        let (center, presenter, view) = make()
        center.anchorAppeared(.newAgent, view: view)
        center.anchorDisappeared(.drawer, view: view)
        #expect(presenter.closes == 0)
    }

    @Test func resetClosesTheVisibleTipBeforeShowingAgain() {
        let (center, presenter, view) = make()
        center.anchorAppeared(.newAgent, view: view)
        center.resetAll()
        #expect(presenter.closes == 1)
        #expect(presenter.visible == [.newAgent])
    }

    @Test func uiTestLaunchesAreRecognised() {
        #expect(LeoTipCenter.isUnderTest(["GHOSTTY_USER_DEFAULTS_SUITE": "x"]))
        #expect(LeoTipCenter.isUnderTest(["XCTestConfigurationFilePath": "/p"]))
        #expect(!LeoTipCenter.isUnderTest([:]))
    }

    @Test func aDisabledCenterShowsNothing() {
        let (center, presenter, view) = make(enabled: false)
        center.anchorAppeared(.newAgent, view: view)
        #expect(presenter.visible.isEmpty)
    }
}
