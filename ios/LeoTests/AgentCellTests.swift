import LeoFeatures
import LeoKit
import Testing
import UIKit

@testable import Leo

@MainActor
struct AgentCellTests {
    private func findBadge(in view: UIView) -> BadgeView? {
        if let badge = view as? BadgeView { return badge }
        return view.subviews.lazy.compactMap { findBadge(in: $0) }.first
    }

    private func laidOut(_ cell: AgentCell) -> AgentCell {
        cell.frame = CGRect(x: 0, y: 0, width: 402, height: 60)
        cell.layoutIfNeeded()
        return cell
    }

    @Test func reconfigureKeepsTheIndicatorInPlace() throws {
        let cell = AgentCell()
        cell.setAccessories(badge: nil, indicator: .progress(fraction: 0.25))
        let host = try #require(laidOut(cell).taskIndicator.superview)
        cell.setAccessories(badge: nil, indicator: .progress(fraction: 0.25))
        cell.setAccessories(badge: nil, indicator: .progress(fraction: 0.5))
        #expect(laidOut(cell).taskIndicator.superview === host)
    }

    @Test func indicatorGoesAwayWhenTheTaskDoes() {
        let cell = AgentCell()
        cell.setAccessories(badge: nil, indicator: .progress(fraction: 0.5))
        _ = laidOut(cell)
        cell.setAccessories(badge: nil, indicator: nil)
        #expect(laidOut(cell).taskIndicator.superview == nil)
    }

    @Test func needsInputBadgeKeepsItsFittedWidthSoItCannotCollapseOntoTheChevron() {
        let cell = AgentCell()
        cell.setAccessories(badge: .init(text: "Needs Input", tint: .systemOrange), indicator: nil)
        #expect((findBadge(in: laidOut(cell))?.bounds.width ?? 0) > 40)
    }

    @Test func anUnchangedBadgeIsNotRebuiltOnTheTick() throws {
        let cell = AgentCell()
        let badge = AgentCell.Badge(text: "Needs Input", tint: .systemOrange)
        cell.setAccessories(badge: badge, indicator: nil)
        let first = try #require(findBadge(in: laidOut(cell)))
        cell.setAccessories(badge: badge, indicator: nil)
        #expect(findBadge(in: laidOut(cell)) === first)
    }

    private func hasTimeLabel(_ cell: AgentCell) -> Bool { cell.accessories.count > 1 }  // the time label rides beside the chevron

    @Test func compactRowShowsRelativeTimeUnlessABadgeTakesTheSlot() {
        let now = Date()
        let stamp = ISO8601DateFormatter().string(from: now.addingTimeInterval(-300))
        let idle = Agent(name: "a", status: .running, lastActivityAt: stamp)
        let cell = AgentCell()
        cell.configure(agent: idle, mode: .compact, showsRowTiles: false, now: now)
        #expect(hasTimeLabel(cell))
        let rows = AgentCell()
        rows.configure(agent: idle, mode: .row, showsRowTiles: false, now: now)
        #expect(!hasTimeLabel(rows))
    }

    @Test func reusedCellDropsTheFocusLabelWhenReconfiguredAsARow() {
        let cell = AgentCell()
        cell.configure(agent: Agent(name: "a", status: .running), mode: .focusCard, showsRowTiles: false, now: Date())
        #expect(cell.accessibilityLabel?.contains("focus agent") == true)
        cell.configure(agent: Agent(name: "b", status: .running), mode: .row, showsRowTiles: false, now: Date())
        #expect(cell.accessibilityLabel?.contains("focus agent") != true)
    }

    /// A cell in a window, where trait overrides resolve.
    private func hosted() -> (AgentCell, UIWindow) {
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 402, height: 200))
        let cell = AgentCell()
        window.addSubview(cell)
        window.isHidden = false
        return (cell, window)
    }

    @Test func aTextSizeChangeRemeasuresTheBadgeInsteadOfKeepingItsPinnedFrame() throws {
        let (cell, window) = hosted()
        defer { window.isHidden = true }
        let badge = AgentCell.Badge(text: "Needs Input", tint: .systemOrange)
        cell.setAccessories(badge: badge, indicator: nil)
        let first = try #require(findBadge(in: laidOut(cell)))
        cell.traitOverrides.preferredContentSizeCategory = .extraExtraExtraLarge
        cell.setAccessories(badge: badge, indicator: nil)
        let second = try #require(findBadge(in: laidOut(cell)))
        #expect(second !== first)
    }

    @Test func theCellRemeasuresItselfWhenTheTextSizeChanges() throws {
        let (cell, window) = hosted()
        defer { window.isHidden = true }
        cell.setAccessories(badge: .init(text: "Needs Input", tint: .systemOrange), indicator: nil)
        let first = try #require(findBadge(in: laidOut(cell)))
        cell.traitOverrides.preferredContentSizeCategory = .extraExtraExtraLarge
        let second = try #require(findBadge(in: laidOut(cell)))
        #expect(second !== first)
    }

    @Test func accessibilityTextSizesDropTheBadgeSoTheTitleKeepsTheRow() {
        let (cell, window) = hosted()
        defer { window.isHidden = true }
        cell.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        cell.setAccessories(badge: .init(text: "Needs Input", tint: .systemOrange), indicator: nil)
        #expect(findBadge(in: laidOut(cell)) == nil)
    }

    @Test func accessibilityTextSizesKeepTheTaskIndicator() {
        let (cell, window) = hosted()
        defer { window.isHidden = true }
        cell.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        cell.setAccessories(badge: .init(text: "Needs Input", tint: .systemOrange), indicator: .progress(fraction: 0.5))
        #expect(laidOut(cell).taskIndicator.superview != nil)
    }

    @Test func aLongBadgeIsCappedSoTheTitleKeepsItsRoom() throws {
        let cell = AgentCell()
        _ = laidOut(cell)
        cell.setAccessories(badge: .init(text: "Needs Input Needs Input Needs Input", tint: .systemOrange), indicator: nil)
        let width = try #require(findBadge(in: laidOut(cell))).bounds.width
        #expect(width <= cell.bounds.width * AgentCell.badgeWidthFraction)
    }

    @Test func aBadgeThatFitsKeepsItsFittedWidth() throws {
        let cell = AgentCell()
        _ = laidOut(cell)
        cell.setAccessories(badge: .init(text: "Idle", tint: .systemIndigo), indicator: nil)
        let width = try #require(findBadge(in: laidOut(cell))).bounds.width
        #expect(width > 20 && width < cell.bounds.width * AgentCell.badgeWidthFraction)
    }

    @Test func aTaskDetailLineWrapsOnlyAtAccessibilityTextSizes() {
        let (cell, window) = hosted()
        defer { window.isHidden = true }
        #expect(cell.detailLineLimit(hasTask: true) == 1)
        #expect(cell.detailLineLimit(hasTask: false) == 2)
        cell.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        _ = laidOut(cell)
        #expect(cell.detailLineLimit(hasTask: true) == 0)
        #expect(cell.detailLineLimit(hasTask: false) == 2)
    }

    @Test func switchingToAnAccessibilitySizeRewrapsTheDetailLine() throws {
        let (cell, window) = hosted()
        defer { window.isHidden = true }
        var content = UIListContentConfiguration.subtitleCell()
        content.text = "beta"
        content.secondaryText = "image export · no update for 18m"
        content.secondaryTextProperties.numberOfLines = cell.detailLineLimit(hasTask: true)
        cell.contentConfiguration = content
        cell.setAccessories(badge: nil, indicator: nil)
        _ = laidOut(cell)
        cell.traitOverrides.preferredContentSizeCategory = .accessibilityExtraExtraExtraLarge
        _ = laidOut(cell)
        let lines = (cell.contentConfiguration as? UIListContentConfiguration)?.secondaryTextProperties.numberOfLines
        #expect(lines == 0)
    }

    @Test func indeterminateTaskShowsNoIndicatorAndDeterminateShowsAStaticPie() throws {
        #expect(LeoTaskIndicator.progress(fraction: nil).shownOnRow == nil)
        #expect(LeoTaskIndicator.progress(fraction: 0.5).shownOnRow == .progress(fraction: 0.5))
        let view = TaskIndicatorView()
        view.apply(.progress(fraction: 0.5))
        #expect(view.subviews.allSatisfy { !($0 is UIActivityIndicatorView) })
        #expect(view.layer.sublayers?.contains { $0 is CAShapeLayer && !$0.isHidden } == true)
    }

    private func compactCell() -> AgentCell {
        let cell = AgentCell()
        cell.configure(agent: Agent(name: "zeus", status: .running), mode: .compact, showsRowTiles: false, now: Date())
        return cell
    }

    @Test func aCompactRowShowsNoSubtitle() throws {
        let content = try #require(compactCell().contentConfiguration as? UIListContentConfiguration)
        #expect(content.text == "zeus")
        #expect(content.secondaryText == nil)
    }

    @Test func aRowKeepsItsSubtitle() throws {
        let cell = AgentCell()
        cell.configure(agent: Agent(name: "zeus", status: .running), mode: .row, showsRowTiles: false, now: Date())
        let content = try #require(cell.contentConfiguration as? UIListContentConfiguration)
        #expect(content.secondaryText == Agent(name: "zeus", status: .running).summary)
        #expect(content.secondaryText?.isEmpty == false)
    }

    @Test func aCompactRowIsAtLeastATapTargetTall() {
        let fitted = laidOut(compactCell()).systemLayoutSizeFitting(
            CGSize(width: 402, height: UIView.layoutFittingCompressedSize.height),
            withHorizontalFittingPriority: .required, verticalFittingPriority: .fittingSizeLevel
        )
        #expect(fitted.height >= AgentCell.minimumTapHeight)
    }
}
