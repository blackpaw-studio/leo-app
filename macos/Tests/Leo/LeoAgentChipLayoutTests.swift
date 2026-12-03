import CoreGraphics
import Testing

@testable import Ghostty

/// Chips wrap into equal columns: two across a narrow sidebar, three across a
/// wide one, one below that. Widths are the row's content width.
struct LeoAgentChipLayoutTests {
    private func columns(_ width: CGFloat) -> Int {
        LeoChipFlowLayout.columns(width: width, minChip: LeoAgentChipMetrics.minWidth, spacing: LeoAgentChipMetrics.spacing)
    }

    @Test func twoColumnsAtTheNarrowSidebarWidths() {
        #expect(columns(LeoAgentChipMetrics.rowWidth(forSidebar: 200)) == 2)
        #expect(columns(LeoAgentChipMetrics.rowWidth(forSidebar: 220)) == 2)
    }

    @Test func threeColumnsAtThreeHundred() {
        #expect(columns(LeoAgentChipMetrics.rowWidth(forSidebar: 300)) == 3)
    }

    @Test func belowTheTwoColumnMinimumItDropsToOne() {
        #expect(columns(LeoAgentChipMetrics.rowWidth(forSidebar: 120)) == 1)
        #expect(columns(0) == 1)
        #expect(columns(.infinity) == 1)
    }

    @Test func columnsNeverExceedTheMembers() {
        let widths = LeoChipFlowLayout.columnWidths(width: 300, count: 1, minChip: LeoAgentChipMetrics.minWidth, spacing: LeoAgentChipMetrics.spacing)
        #expect(widths.count == 1)
    }

    @Test func columnsFillTheWidthExactly() {
        let layout = LeoChipFlowLayout.columnWidths(width: 270, count: 6, minChip: LeoAgentChipMetrics.minWidth, spacing: LeoAgentChipMetrics.spacing)
        let used = layout.reduce(0, +) + CGFloat(layout.count - 1) * LeoAgentChipMetrics.spacing
        #expect(abs(used - 270) < 0.001)
    }
}
