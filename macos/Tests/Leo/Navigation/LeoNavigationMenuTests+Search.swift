import Testing

@testable import Ghostty

/// ⇧⌘F opens Project Search; ⌘G/⇧⌘G step through its results only while Search is the
/// navigator in use and the editor's own find bar is closed (plan decision 10).
extension LeoNavigationMenuTests {
    @Test
    func shiftCommandFIsProjectSearchAlone() throws {
        let shortcuts = try LeoMenuXib.shortcuts()

        let search = shortcuts.filter { $0.action == "showLeoProjectSearch:" }

        #expect(search.map(\.title) == ["Search in Workspace…"])
        #expect(search.map(\.shortcut) == ["⇧⌘f"])
        #expect(shortcuts.filter { $0.shortcut == "⇧⌘f" && $0.action != "showLeoProjectSearch:" }.isEmpty)
    }

    @Test
    func cmdGStepsResultsOnlyWhenSearchFocused() {
        typealias Stepping = LeoSearchResultStepping

        // The Search navigator holds the keyboard: ⌘G is its.
        #expect(Stepping.steps(focus: .searchNavigator, searchIsLastNavigator: true, hasResults: true))
        // The editor took focus from a result: still Search's, while its find bar is closed.
        #expect(Stepping.steps(focus: .editor(findBarShown: false), searchIsLastNavigator: true, hasResults: true))
        #expect(!Stepping.steps(focus: .editor(findBarShown: true), searchIsLastNavigator: true, hasResults: true))
        // Files or Changes was the navigator in use: the editor's finder keeps ⌘G.
        #expect(!Stepping.steps(focus: .editor(findBarShown: false), searchIsLastNavigator: false, hasResults: true))
        // Nothing to step through.
        #expect(!Stepping.steps(focus: .editor(findBarShown: false), searchIsLastNavigator: true, hasResults: false))
        #expect(!Stepping.steps(focus: .searchNavigator, searchIsLastNavigator: true, hasResults: false))
        // A terminal keeps Ghostty's search bindings.
        #expect(!Stepping.steps(focus: .other, searchIsLastNavigator: true, hasResults: true))
    }
}
