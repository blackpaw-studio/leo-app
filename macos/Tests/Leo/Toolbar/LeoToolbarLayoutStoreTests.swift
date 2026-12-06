import AppKit
import Testing

@testable import Ghostty

struct LeoToolbarLayoutStoreTests {
    typealias Identifier = NSToolbarItem.Identifier

    private func makeStore(_ defaults: UserDefaults = LeoInMemoryDefaults()) -> LeoToolbarLayoutStore {
        LeoToolbarLayoutStore(defaults: defaults)
    }

    @Test func withNothingSavedTheDefaultOrderComesBack() {
        #expect(makeStore().restoredOrder() == LeoAgentToolbarItems.defaultOrder)
    }

    @Test func aSavedLayoutRoundTripsWithTheAppManagedItemsPutBack() {
        let store = makeStore()
        let custom: [Identifier] = [
            .leoTitleMenu, .flexibleSpace, .leoActivity, .flexibleSpace, .leoAgentPane, .leoInterrupt, .leoViewSwitch, .leoMore,
        ]
        store.save(custom)

        let restored = store.restoredOrder()
        // What the user arranged keeps its order; Files and Browser (removed) stay gone.
        #expect(restored.filter { custom.contains($0) } == custom)
        #expect(!restored.contains(.leoFiles) && !restored.contains(.leoBrowser))
        // The app-managed items are back, each ahead of the item that follows it by default.
        #expect(restored.contains(.leoSidebarToggle) && restored.contains(.leoSplitSeparator))
        #expect(restored.contains(.leoUpdate) && restored.contains(.leoResetZoom))
        #expect(restored.first == .leoSidebarToggle)
    }

    @Test func savingLeavesTheAppManagedItemsOutOfTheStoredList() {
        let defaults = LeoInMemoryDefaults()
        makeStore(defaults).save(LeoAgentToolbarItems.defaultOrder)

        let stored = defaults.stringArray(forKey: LeoToolbarLayoutStore.key) ?? []
        for managed in LeoAgentToolbarItems.appManaged {
            #expect(!stored.contains(managed.rawValue), "\(managed.rawValue) was stored")
        }
        #expect(stored.contains(Identifier.leoFiles.rawValue))
    }

    @Test func unknownAndRepeatedIdentifiersAreDropped() {
        let defaults = LeoInMemoryDefaults()
        defaults.set(
            ["leo.toolbar.gone", Identifier.leoFiles.rawValue, Identifier.leoFiles.rawValue, Identifier.leoMore.rawValue],
            forKey: LeoToolbarLayoutStore.key)

        let restored = makeStore(defaults).restoredOrder()

        #expect(!restored.contains(Identifier("leo.toolbar.gone")))
        #expect(restored.filter { $0 == .leoFiles }.count == 1)
    }

    @Test func aMissingImmovableItemIsRestoredAheadOfItsDefaultSuccessor() {
        let defaults = LeoInMemoryDefaults()
        // The switch is missing: it belongs after Agent Pane and before Interrupt.
        defaults.set(
            [Identifier.leoTitleMenu, .leoActivity, .leoFiles, .leoAgentPane, .leoInterrupt, .leoMore].map(\.rawValue),
            forKey: LeoToolbarLayoutStore.key)

        let restored = makeStore(defaults).restoredOrder()

        let switchIndex = try? #require(restored.firstIndex(of: .leoViewSwitch))
        #expect(switchIndex == restored.firstIndex(of: .leoInterrupt).map { $0 - 1 })
    }

    @Test func aRestoredItemLandsAheadOfTheWholeGroupItBelongsBefore() {
        let defaults = LeoInMemoryDefaults()
        // Files is gone and the user put Agent Pane before Browser: the pill
        // (and reset zoom) belong ahead of both, not between them.
        defaults.set(
            [Identifier.leoTitleMenu, .leoActivity, .leoAgentPane, .leoBrowser, .leoViewSwitch, .leoMore].map(\.rawValue),
            forKey: LeoToolbarLayoutStore.key)

        let restored = makeStore(defaults).restoredOrder()

        // Changes, new since the layout was saved, joins the toggle group at its default place.
        let group = [Identifier.leoAgentPane, .leoBrowser, .leoChanges].compactMap { restored.firstIndex(of: $0) }
        #expect(restored.firstIndex(of: .leoUpdate) == group.min().map { $0 - 1 })
        #expect(restored.firstIndex(of: .leoResetZoom).map { $0 < (restored.firstIndex(of: .leoUpdate) ?? 0) } == true)
    }

    // MARK: Items added after a layout was saved

    /// A list saved before the Changes button existed: it never had the identifier.
    private static let beforeChanges: [Identifier] = [
        .leoTitleMenu, .leoActivity, .leoFiles, .leoBrowser, .leoIDELayout, .leoAgentPane, .leoViewSwitch, .leoInterrupt, .leoMore,
    ]

    @Test func aLayoutSavedBeforeChangesExistedGainsItInItsDefaultSlot() {
        let defaults = LeoInMemoryDefaults()
        defaults.set(Self.beforeChanges.map(\.rawValue), forKey: LeoToolbarLayoutStore.key)

        let restored = makeStore(defaults).restoredOrder()

        let changes = restored.firstIndex(of: .leoChanges)
        #expect(changes != nil, "\(restored.map(\.rawValue))")
        #expect(changes == restored.firstIndex(of: .leoFiles).map { $0 - 1 }, "Changes sits just ahead of Files, as by default")
    }

    @Test func changesTheUserRemovedAfterSeeingItStaysRemoved() {
        let store = makeStore()
        // The user opened Customize with Changes in the toolbar and dragged it out.
        let withoutChanges = store.restoredOrder().filter { $0 != .leoChanges }
        store.save(withoutChanges)

        #expect(!store.restoredOrder().contains(.leoChanges))
    }

    @Test func anItemTheUserRemovedBeforeItWasNewStaysRemovedToo() {
        let defaults = LeoInMemoryDefaults()
        defaults.set(Self.beforeChanges.filter { $0 != .leoBrowser }.map(\.rawValue), forKey: LeoToolbarLayoutStore.key)

        let restored = makeStore(defaults).restoredOrder()

        #expect(!restored.contains(.leoBrowser))
        #expect(restored.contains(.leoChanges))
    }

    @Test func anInjectedStoreNeverTouchesTheStandardDefaults() {
        let key = LeoToolbarLayoutStore.key
        let before = UserDefaults.standard.object(forKey: key) as? [String]

        makeStore().save([.leoTitleMenu, .leoMore])

        #expect(UserDefaults.standard.object(forKey: key) as? [String] == before)
    }
}
