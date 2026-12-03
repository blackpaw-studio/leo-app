import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// The Agents menu's Move to Section ▸ and the row's context menu list the
/// same items: the agent's own section is checked and can't be chosen again.
@MainActor struct LeoSectionMenuBuilderTests {
    private let layout = LeoSectionLayout(rev: 1, sections: [
        LeoAgentSection(id: "s1", name: "One", density: .rows, agents: ["a"]),
        LeoAgentSection(id: "s2", name: "Two", density: .rows, agents: []),
    ])

    @Test func theAgentsOwnSectionIsTheOnlyItemThatCannotBeChosen() {
        let items = LeoSectionMenu.items(layout: layout, agent: "a", isPinned: false)
        #expect(items.filter { !$0.isEnabled } == [.section(id: "s1", name: "One", isCurrent: true)])
    }

    @Test func theMenuBarSubmenuChecksAndDisablesTheCurrentSection() {
        let menu = LeoSectionNSMenu.make(items: LeoSectionMenu.items(layout: layout, agent: "a", isPinned: false), actions: LeoSectionMenuActions())
        let byTitle = Dictionary(uniqueKeysWithValues: menu.items.filter { !$0.isSeparatorItem }.map { ($0.title, $0) })
        #expect(byTitle["One"]?.state == .on)
        #expect(byTitle["One"]?.isEnabled == false)
        #expect(byTitle["Two"]?.state == .off)
        #expect(byTitle["Two"]?.isEnabled == true)
        #expect(byTitle["New Section…"]?.isEnabled == true)
        #expect(byTitle["Remove from Section"]?.isEnabled == true)
    }

    // MARK: Make Focus Agent

    private let focusLayout = LeoSectionLayout(rev: 1, sections: [
        LeoAgentSection(id: "f", name: "Focus", density: .tiles, styleRaw: "focus", agents: ["a", "b"]),
        LeoAgentSection(id: "t", name: "Tiles", density: .tiles, styleRaw: "", agents: ["c"]),
    ])

    @Test func makeFocusIsOfferedOnAFocusSectionsHelpersOnly() {
        #expect(LeoSectionMenu.items(layout: focusLayout, agent: "b", isPinned: false).contains(.makeFocus))
        #expect(!LeoSectionMenu.items(layout: focusLayout, agent: "a", isPinned: false).contains(.makeFocus))
    }

    @Test func makeFocusIsNotOfferedOutsideAFocusSection() {
        #expect(!LeoSectionMenu.items(layout: focusLayout, agent: "c", isPinned: false).contains(.makeFocus))
        #expect(!LeoSectionMenu.items(layout: focusLayout, agent: "loose", isPinned: false).contains(.makeFocus))
        #expect(!LeoSectionMenu.items(layout: nil, agent: "b", isPinned: false).contains(.makeFocus))
    }

    @Test func theMenuBarSubmenuRunsMakeFocus() {
        var fired = 0
        let actions = LeoSectionMenuActions(makeFocus: { fired += 1 })
        let menu = LeoSectionNSMenu.make(items: LeoSectionMenu.items(layout: focusLayout, agent: "b", isPinned: false), actions: actions)
        let item = menu.items.first { $0.title == "Make Focus Agent" }
        #expect(item != nil)
        if let item { _ = item.target?.perform(item.action, with: item) }
        #expect(fired == 1)
    }
}
