import AppKit

/// The user's toolbar arrangement, kept in defaults across launches.
///
/// AppKit's own `autosavesConfiguration` stores a layout under the toolbar's
/// identifier, and each agent window's toolbar has an identifier of its own
/// (`LeoAgentToolbar`), so a layout saved that way would never load again.
/// The store keeps one list for every window instead.
///
/// The list holds what the user can arrange. The app-managed items (sidebar
/// toggle, separator, update pill, reset zoom) follow window state, so they
/// are never saved, and `restoredOrder` puts them back where the default
/// order has them.
///
/// The store also remembers which items the user has been offered (`seenKey`), saved with every
/// layout. An item the saved layout lacks and the user was never offered, one added in a later
/// release, comes back at its default position; one the user was offered and removed stays removed.
struct LeoToolbarLayoutStore {
    static let key = "leo.toolbar.items"
    static let seenKey = "leo.toolbar.seenItems"

    /// What a layout saved before `seenKey` existed had been offered: every item but the ones added
    /// since. A new item goes in `LeoAgentToolbarItems.defaultOrder` and nowhere here.
    private static let offeredBeforeTracking: Set<String> = {
        let identifiers: [NSToolbarItem.Identifier] = [
            .leoSidebarToggle, .leoSplitSeparator, .leoTitleMenu, .leoActivity, .leoResetZoom, .leoUpdate, .leoFiles, .leoBrowser,
            .leoIDELayout, .leoAgentPane, .leoViewSwitch, .leoInterrupt, .leoMore, .flexibleSpace,
        ]
        return Set(identifiers.map(\.rawValue))
    }()

    let defaults: UserDefaults

    func save(_ identifiers: [NSToolbarItem.Identifier]) {
        let kept = Self.deduplicated(identifiers.filter { Self.isKnown($0) && !LeoAgentToolbarItems.appManaged.contains($0) })
        defaults.set(kept.map(\.rawValue), forKey: Self.key)
        // Whatever this build offers, the user has now seen.
        defaults.set(LeoAgentToolbarItems.defaultOrder.map(\.rawValue), forKey: Self.seenKey)
    }

    var hasSavedLayout: Bool { defaults.stringArray(forKey: Self.key) != nil }

    /// The saved layout, cleaned up; the default order when nothing is saved.
    func restoredOrder() -> [NSToolbarItem.Identifier] {
        guard let saved = defaults.stringArray(forKey: Self.key) else { return LeoAgentToolbarItems.defaultOrder }
        let identifiers = saved.map { NSToolbarItem.Identifier($0) }
        let cleaned = Self.deduplicated(identifiers.filter { Self.isKnown($0) })
        let offered = defaults.stringArray(forKey: Self.seenKey).map(Set.init) ?? Self.offeredBeforeTracking
        return Self.restoringMissingItems(in: cleaned, neverOffered: offered)
    }

    private static func isKnown(_ identifier: NSToolbarItem.Identifier) -> Bool {
        identifier == .flexibleSpace || LeoAgentToolbarItems.defaultOrder.contains(identifier)
    }

    /// Flexible spaces repeat; every other item appears once.
    private static func deduplicated(_ identifiers: [NSToolbarItem.Identifier]) -> [NSToolbarItem.Identifier] {
        var seen = Set<NSToolbarItem.Identifier>()
        return identifiers.filter { $0 == .flexibleSpace || seen.insert($0).inserted }
    }

    /// Puts each missing app-managed or immovable item, and each item the user was never offered,
    /// back ahead of the earliest-placed item that follows it in the default order, or at the end
    /// when none is. Earliest in the list, not in the default order: with the user's toggles
    /// rearranged or removed, the update pill still lands ahead of the whole toggle group rather
    /// than between its toggles.
    private static func restoringMissingItems(in saved: [NSToolbarItem.Identifier], neverOffered offered: Set<String>) -> [NSToolbarItem.Identifier] {
        let order = LeoAgentToolbarItems.defaultOrder
        let required = order.filter {
            LeoAgentToolbarItems.immovable.contains($0) || LeoAgentToolbarItems.appManaged.contains($0) || !offered.contains($0.rawValue)
        }
        return required.reduce(saved) { list, identifier in
            guard !list.contains(identifier), let home = order.firstIndex(of: identifier) else { return list }
            let index = order[(home + 1)...].compactMap { list.firstIndex(of: $0) }.min() ?? list.count
            return Array(list[..<index]) + [identifier] + Array(list[index...])
        }
    }
}
