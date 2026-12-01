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
}
