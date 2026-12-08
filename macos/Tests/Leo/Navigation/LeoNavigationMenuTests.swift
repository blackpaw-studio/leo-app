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

    @Test
    func shiftCmdOOpensGoToSymbol() throws {
        let shortcuts = try LeoMenuXib.shortcuts()

        let symbol = shortcuts.filter { $0.action == "showLeoGoToSymbol:" }
        let holders = shortcuts.filter { $0.shortcut == "⇧⌘o" }

        #expect(symbol.map(\.title) == ["Go to Symbol…"])
        #expect(holders.map(\.action) == ["showLeoGoToSymbol:"])
    }

    @Test
    func openFileInEditorKeepsItsItemWithoutAShortcut() throws {
        #expect(try LeoMenuXib.titles(forAction: "openFileInLeoEditor:") == ["Open File in Editor…"])
        #expect(try LeoMenuXib.shortcuts().filter { $0.action == "openFileInLeoEditor:" }.isEmpty)
    }
}
