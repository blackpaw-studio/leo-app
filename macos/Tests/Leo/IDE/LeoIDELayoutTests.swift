import Combine
import Foundation
import Testing

@testable import Ghostty

@MainActor
struct LeoIDELayoutTests {
    private func defaults() -> UserDefaults {
        let name = "LeoIDELayoutTests.\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: name)!
        defaults.removePersistentDomain(forName: name)
        return defaults
    }

    @Test(arguments: [LeoIDELayout.dock, .split])
    func placementIsClassicUnlessFilesIsOpenOnAnAgentRow(_ layout: LeoIDELayout) {
        #expect(LeoIDEPlacement.resolve(filesOpen: false, isAgentRow: true, layout: layout) == .classic)
        #expect(LeoIDEPlacement.resolve(filesOpen: true, isAgentRow: false, layout: layout) == .classic)
        #expect(LeoIDEPlacement.resolve(filesOpen: false, isAgentRow: false, layout: layout) == .classic)
    }

    @Test
    func filesOpenOnAnAgentRowFollowsTheLayout() {
        #expect(LeoIDEPlacement.resolve(filesOpen: true, isAgentRow: true, layout: .dock) == .dock)
        #expect(LeoIDEPlacement.resolve(filesOpen: true, isAgentRow: true, layout: .split) == .split)
    }

    @Test
    func theLayoutDefaultsToDock() {
        #expect(LeoIDELayoutStore(defaults: defaults()).layout == .dock)
    }

    @Test
    func anUnknownStoredValueIsDock() {
        let defaults = defaults()
        defaults.set("sideways", forKey: LeoIDELayoutStore.key)
        #expect(LeoIDELayoutStore(defaults: defaults).layout == .dock)
    }

    @Test
    func theChoicePersistsAcrossStores() {
        let defaults = defaults()
        LeoIDELayoutStore(defaults: defaults).set(.split)
        #expect(LeoIDELayoutStore(defaults: defaults).layout == .split)
    }

    @Test
    func toggleFlipsAndPublishesEachChangeOnce() {
        let store = LeoIDELayoutStore(defaults: defaults())
        var seen: [LeoIDELayout] = []
        let subscription = store.changes.sink { seen.append($0) }
        store.toggle()
        store.set(.split)
        store.toggle()
        #expect(seen == [.split, .dock])
        subscription.cancel()
    }

    @Test
    func aStoreWithoutDefaultsKeepsTheChoiceInMemory() {
        let store = LeoIDELayoutStore(defaults: nil)
        store.set(.split)
        #expect(store.layout == .split)
    }
}
