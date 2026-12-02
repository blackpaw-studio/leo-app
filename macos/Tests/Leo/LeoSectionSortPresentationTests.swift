import Testing

@testable import Ghostty
@testable import LeoKit

/// The header's Sort By menu and the spoken sort (spec 2026-12-02-section-sort).
struct LeoSectionSortPresentationTests {
    @Test func theMenuOffersEveryModeInOrderWithTheCurrentOneChecked() {
        let items = LeoSectionSortPresentation.menuItems(current: .name)
        #expect(items.map(\.title) == ["Manual", "Name", "Recent Activity", "Status", "Created"])
        #expect(items.map(\.sort) == [.manual, .name, .activity, .status, .created])
        #expect(items.map(\.isChecked) == [false, true, false, false, false])
    }

    @Test func aModeThisBuildDoesNotKnowChecksManual() {
        #expect(LeoSectionSortPresentation.menuItems(current: .unknown("rank")).map(\.isChecked) == [true, false, false, false, false])
    }

    @Test func theAccessibilityValueNamesTheSortUnlessItIsManual() {
        #expect(LeoSectionSortPresentation.accessibilityValue(isCollapsed: false, sort: .manual) == "Expanded")
        #expect(LeoSectionSortPresentation.accessibilityValue(isCollapsed: false, sort: .name) == "Expanded, sorted by name")
        #expect(LeoSectionSortPresentation.accessibilityValue(isCollapsed: true, sort: .activity) == "Collapsed, sorted by recent activity")
        #expect(LeoSectionSortPresentation.accessibilityValue(isCollapsed: false, sort: .unknown("rank")) == "Expanded")
    }
}
