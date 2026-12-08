import Testing

@testable import Ghostty

/// ⌘P is Quick Open, and nothing else holds it.
struct LeoNavigationMenuTests {
    @Test
    func commandPIsQuickOpenAlone() throws {
        let shortcuts = try LeoMenuXib.shortcuts()

        let quickOpen = shortcuts.filter { $0.action == "showLeoQuickOpen:" }

        #expect(quickOpen.map(\.title) == ["Quick Open…"])
        #expect(quickOpen.map(\.shortcut) == ["⌘p"])
        #expect(LeoMenuXib.intruders(onCommand: "p", ownedBy: "showLeoQuickOpen:", in: shortcuts).isEmpty)
    }
}
