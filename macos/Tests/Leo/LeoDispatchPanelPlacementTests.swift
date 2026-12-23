import Foundation
import Testing

@testable import Ghostty

struct LeoDispatchPanelPlacementTests {
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let size = CGSize(width: 280, height: 200)

    private func frame(beside anchor: CGRect, size: CGSize? = nil) -> CGRect {
        LeoDispatchPanelPlacement.frame(size: size ?? self.size, beside: anchor, in: screen)
    }

    @Test func itSitsRightOfTheAgentWithTheirTopsLevel() {
        let anchor = CGRect(x: 100, y: 500, width: 40, height: 40)
        let frame = frame(beside: anchor)
        #expect(frame.minX >= anchor.maxX)
        #expect(frame.maxY == anchor.maxY)
        #expect(frame.size == size)
    }

    @Test func itFlipsLeftWhenTheRightHasNoRoom() {
        let anchor = CGRect(x: 900, y: 500, width: 40, height: 40)
        let frame = frame(beside: anchor)
        #expect(frame.maxX <= anchor.minX)
        #expect(screen.contains(frame))
    }

    @Test(arguments: [0, 760]) func itStaysOnTheScreenAboveAndBelow(y: Int) {
        let frame = frame(beside: CGRect(x: 100, y: CGFloat(y), width: 40, height: 40))
        #expect(screen.contains(frame))
    }

    @Test func oneTallerThanTheScreenKeepsItsTopOnIt() {
        let frame = frame(beside: CGRect(x: 100, y: 500, width: 40, height: 40), size: CGSize(width: 280, height: 900))
        #expect(frame.maxY == screen.maxY)
    }
}
