import Testing

@testable import Ghostty
@testable import LeoKit

/// The section header's Style menu: which style is checked and which items an
/// older daemon (one that doesn't store `style`) can't take.
struct LeoSectionStylePresentationTests {
    @Test func menuListsEveryStyleInOrder() {
        let items = LeoSectionStylePresentation.menuItems(current: .rows, supportsStyle: true)
        #expect(items.map(\.title) == ["Rows", "Compact", "Tiles", "Chips", "Focus"])
        #expect(items.map(\.style) == LeoSectionStyle.selectable)
    }

    @Test func exactlyTheCurrentStyleIsChecked() {
        for current in LeoSectionStyle.selectable {
            let checked = LeoSectionStylePresentation.menuItems(current: current, supportsStyle: true).filter(\.isChecked)
            #expect(checked.map(\.style) == [current])
        }
    }

    @Test func anUnknownStyleChecksItsDensityFallback() {
        let checked = LeoSectionStylePresentation.menuItems(current: .unknown("cards"), supportsStyle: true).filter(\.isChecked)
        #expect(checked.map(\.style) == [.rows])
    }

    @Test func aDaemonWithoutStyleDisablesTheNewStylesOnly() {
        let items = LeoSectionStylePresentation.menuItems(current: .rows, supportsStyle: false)
        #expect(items.filter { !$0.isEnabled }.map(\.style) == [.compact, .chips, .focus])
        #expect(items.filter(\.isEnabled).map(\.style) == [.rows, .tiles])
        #expect(items.filter { !$0.isEnabled }.allSatisfy { $0.help == "Update leo on this machine" })
        #expect(items.filter(\.isEnabled).allSatisfy { $0.help == nil })
    }

    @Test func aDaemonWithStyleEnablesEveryItem() {
        let items = LeoSectionStylePresentation.menuItems(current: .focus, supportsStyle: true)
        #expect(items.allSatisfy { $0.isEnabled })
        #expect(items.allSatisfy { $0.help == nil })
    }

    @Test func choosingTheCheckedStyleSendsNothing() {
        for current in LeoSectionStyle.selectable {
            let checked = LeoSectionStylePresentation.menuItems(current: current, supportsStyle: true).first { $0.isChecked }
            #expect(checked.flatMap { LeoSectionStylePresentation.operation(choosing: $0, in: "s1") } == nil)
        }
    }

    @Test func anUnknownStyleSurvivesAClickOnItsCheckedFallback() throws {
        let items = LeoSectionStylePresentation.menuItems(current: .unknown("grid9"), supportsStyle: true)
        let rows = try #require(items.first { $0.isChecked })
        #expect(rows.style == .rows)
        #expect(LeoSectionStylePresentation.operation(choosing: rows, in: "s1") == nil)
    }

    @Test func choosingAnotherStyleSetsIt() throws {
        let items = LeoSectionStylePresentation.menuItems(current: .rows, supportsStyle: true)
        let chips = try #require(items.first { $0.style == .chips })
        #expect(LeoSectionStylePresentation.operation(choosing: chips, in: "s1") == .setStyle(id: "s1", .chips))
    }
}
