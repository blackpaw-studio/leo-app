import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

struct LeoDispatchHoverGeometryTests {
    private let a = LeoAgentRow.ID(host: .local, name: "a")
    private let popover = CGRect(x: 100, y: 0, width: 200, height: 200)

    @Test func headingTowardThePopoverCounts() {
        #expect(LeoDispatchHoverGeometry.isHeading(from: CGPoint(x: 40, y: 100), to: CGPoint(x: 60, y: 110), toward: popover))
    }

    @Test func headingAwayDoesNot() {
        #expect(!LeoDispatchHoverGeometry.isHeading(from: CGPoint(x: 40, y: 100), to: CGPoint(x: 20, y: 100), toward: popover))
    }

    @Test func movingAlongsideItDoesNot() {
        #expect(!LeoDispatchHoverGeometry.isHeading(from: CGPoint(x: 40, y: 40), to: CGPoint(x: 40, y: 90), toward: popover))
    }

    @Test func aimingJustPastItsEdgeStillCounts() {
        let y = popover.maxY + LeoDispatchHoverGeometry.aim / 2
        #expect(LeoDispatchHoverGeometry.isHeading(from: CGPoint(x: 40, y: y), to: CGPoint(x: 60, y: y), toward: popover))
    }

    @Test func thePopoverWinsOverAnAnchorUnderIt() {
        let anchors = [(id: a, frame: CGRect(x: 90, y: 0, width: 40, height: 40))]
        #expect(LeoDispatchHoverGeometry.region(at: CGPoint(x: 110, y: 10), popover: popover, anchors: anchors) == .popover)
        #expect(LeoDispatchHoverGeometry.region(at: CGPoint(x: 95, y: 10), popover: popover, anchors: anchors) == .agent(a))
        #expect(LeoDispatchHoverGeometry.region(at: CGPoint(x: 50, y: 10), popover: popover, anchors: anchors) == .elsewhere)
    }
}
