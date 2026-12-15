import Testing

@testable import Ghostty
@testable import LeoKit

struct LeoSectionHideStoppedPresentationTests {
    private func section(hide: Bool?) -> LeoAgentSection {
        LeoAgentSection(id: "s", name: "S", density: .rows, hideStopped: hide, agents: [])
    }

    @Test(arguments: [true, false])
    func theItemReflectsTheStoredFlag(hide: Bool) {
        let item = LeoSectionHideStoppedPresentation.menuItem(for: section(hide: hide))
        #expect(item.isChecked == hide)
        #expect(item.isEnabled)
        #expect(item.help == nil)
    }

    @Test func aDaemonWithoutTheFieldDisablesTheItemWithTheStyleMenusHint() {
        let item = LeoSectionHideStoppedPresentation.menuItem(for: section(hide: nil))
        #expect(!item.isEnabled)
        #expect(!item.isChecked)
        #expect(item.help == LeoSectionStylePresentation.updateHint)
    }

    @Test(arguments: [true, false])
    func choosingTheItemSendsTheOpposite(hide: Bool) {
        #expect(LeoSectionHideStoppedPresentation.operation(toggling: section(hide: hide)) == .setHideStopped(id: "s", !hide))
    }

    @Test func theRowReadsAsACountOrAnOfferToHide() {
        #expect(LeoSectionHideStoppedPresentation.rowTitle(LeoStoppedRow(count: 3, isRevealed: false)) == "3 stopped")
        #expect(LeoSectionHideStoppedPresentation.rowTitle(LeoStoppedRow(count: 3, isRevealed: true)) == "Hide 3 stopped")
    }

    @Test func voiceOverNamesTheAction() {
        #expect(LeoSectionHideStoppedPresentation.accessibilityLabel(LeoStoppedRow(count: 1, isRevealed: false)) == "Show 1 stopped agent")
        #expect(LeoSectionHideStoppedPresentation.accessibilityLabel(LeoStoppedRow(count: 2, isRevealed: true)) == "Hide 2 stopped agents")
    }
}
