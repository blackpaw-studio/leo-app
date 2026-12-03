import Testing

@testable import Ghostty
@testable import LeoKit

/// Agents ▸ Pin Agent (⌥⌘P) stays one fixed item; on a host with sections it
/// hides and Move to Section ▸ takes over, as its own item.
@MainActor struct LeoAgentsMenuSectionsTests {
    @Test func pinHidesAndDisablesOnAHostWithSections() {
        #expect(LeoMenuCommands.pinItemState(hostHasSections: true, canTogglePin: true) == .init(isHidden: true, isEnabled: false))
        #expect(LeoMenuCommands.pinItemState(hostHasSections: false, canTogglePin: true) == .init(isHidden: false, isEnabled: true))
        #expect(LeoMenuCommands.pinItemState(hostHasSections: false, canTogglePin: false) == .init(isHidden: false, isEnabled: false))
    }

    @Test func moveToSectionShowsOnlyOnAHostWithSections() {
        #expect(LeoMenuCommands.moveToSectionItemState(hostHasSections: true, canMove: true) == .init(isHidden: false, isEnabled: true))
        #expect(LeoMenuCommands.moveToSectionItemState(hostHasSections: true, canMove: false) == .init(isHidden: false, isEnabled: false))
        #expect(LeoMenuCommands.moveToSectionItemState(hostHasSections: false, canMove: true) == .init(isHidden: true, isEnabled: false))
    }

    @Test func togglingAPinIsANoOpOnAHostWithSections() {
        let id = LeoAgentRow.ID(host: .local, name: "a")
        let store = LeoInMemorySidebarPreferencesStore(.init(sectionsMigratedHosts: [.local]))
        let model = LeoSidebarModel(snapshot: LeoSidebarSnapshot(rows: [], connectivity: .connected, generation: 1), preferencesStore: store)
        model.togglePin(id)
        #expect(model.isPinned(id), "no sections: it pins")
        model.receiveSectionLayout(LeoSectionLayout(rev: 1, sections: []), for: .local)
        model.togglePin(LeoAgentRow.ID(host: .local, name: "b"))
        #expect(!model.isPinned(LeoAgentRow.ID(host: .local, name: "b")), "sections: no stray local pin")
    }

    @Test func theMenuHasPinWithItsShortcutAndAMoveToSectionItemWithNone() throws {
        let pin = try #require(try LeoMenuXib.shortcuts().first { $0.action == "toggleSelectedLeoAgentPin:" })
        #expect(pin.shortcut == "⌥⌘p")
        #expect(try LeoMenuXib.titles(forAction: "moveSelectedLeoAgentToSection:") == ["Move to Section"])
        #expect(try LeoMenuXib.shortcuts().allSatisfy { $0.action != "moveSelectedLeoAgentToSection:" })
    }

    @Test func makeFocusShowsOnlyWhereTheAgentCanTakeTheFocus() {
        #expect(LeoMenuCommands.makeFocusItemState(canMakeFocus: true) == .init(isHidden: false, isEnabled: true))
        #expect(LeoMenuCommands.makeFocusItemState(canMakeFocus: false) == .init(isHidden: true, isEnabled: false))
    }

    @Test func makeFocusIsItsOwnShortcutlessMenuItem() throws {
        #expect(try LeoMenuXib.titles(forAction: "makeSelectedLeoAgentFocus:") == ["Make Focus Agent"])
        #expect(try LeoMenuXib.shortcuts().allSatisfy { $0.action != "makeSelectedLeoAgentFocus:" })
    }
}
