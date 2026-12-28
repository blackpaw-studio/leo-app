import Foundation
import LeoFeatures
import LeoKit
import Testing
import UIKit

@testable import Leo

/// The annotation editor's canvas: where touches land on the image, which
/// touches draw, and typing a text mark.
@MainActor
struct ImageAnnotationCanvasTests {
    /// A touch at a point of the canvas; UIKit offers no way to make a real one.
    private final class FakeTouch: UITouch {
        private let kind: UITouch.TouchType
        var point: CGPoint

        init(_ point: CGPoint, _ kind: UITouch.TouchType = .direct) {
            self.point = point
            self.kind = kind
            super.init()
        }

        override var type: UITouch.TouchType { kind }
        override func location(in view: UIView?) -> CGPoint { point }
        override func preciseLocation(in view: UIView?) -> CGPoint { point }
    }

    private struct NoSuchMark: Error {}

    /// A canvas that keeps its own editing state, as the store does in the app.
    @MainActor
    private final class Host {
        let canvas: ImageAnnotationCanvasView
        let window: UIWindow
        private(set) var editing: ImageAnnotationEditing

        init(pixelSize: CGSize = CGSize(width: 400, height: 200), tool: ImageAnnotationTool = .box) {
            editing = ImageAnnotationEditing(annotation: ImageAnnotation(pixelSize: pixelSize)).picking(tool)
            canvas = ImageAnnotationCanvasView(editing: editing)
            let scene = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first
            window = scene.map { UIWindow(windowScene: $0) } ?? UIWindow(frame: .zero)
            window.rootViewController = UIViewController()
            window.isHidden = false
            canvas.frame = CGRect(x: 0, y: 0, width: 300, height: 400)
            window.rootViewController?.view.addSubview(canvas)
            canvas.onEdit = { [weak self] in self?.apply($0) }
            canvas.render(editing, isEnabled: true)
            canvas.layoutIfNeeded()
        }

        func apply(_ edit: ImageAnnotator.Edit) {
            editing = edit.applied(to: editing) { UUID() }
            canvas.render(editing, isEnabled: true)
        }

        var marks: [ImageMark] { editing.annotation.marks }

        func firstBox() throws -> CGRect {
            guard case .box(let box)? = marks.first?.shape else { throw NoSuchMark() }
            return box
        }

        func firstText() throws -> String {
            guard case .text(let text, _)? = marks.first?.shape else { throw NoSuchMark() }
            return text
        }

        /// A view point over an image-normalized one.
        func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint { canvas.viewport.view(CGPoint(x: x, y: y)) }

        func down(_ touches: UITouch...) { canvas.drawRecognizer.touchesBegan(Set(touches), with: UIEvent()) }
        func move(_ touch: UITouch) { canvas.drawRecognizer.touchesMoved([touch], with: UIEvent()) }
        func up(_ touch: UITouch) { canvas.drawRecognizer.touchesEnded([touch], with: UIEvent()) }

        func drag(from: CGPoint, to: CGPoint) {
            let touch = FakeTouch(from)
            down(touch)
            touch.point = to
            move(touch)
            up(touch)
        }

        func tap(_ point: CGPoint) { drag(from: point, to: point) }
    }

    private func isClose(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        // A hundredth of the image: far below what a finger can aim at.
        zip([lhs.minX, lhs.minY, lhs.maxX, lhs.maxY], [rhs.minX, rhs.minY, rhs.maxX, rhs.maxY]).allSatisfy { abs($0 - $1) < 0.01 }
    }

    // MARK: Position

    @Test func theWholeImageIsShownCentered() {
        let host = Host()
        let rect = host.canvas.viewport.imageRect
        #expect(host.canvas.bounds.insetBy(dx: -1, dy: -1).contains(rect))
        #expect(abs(rect.midX - host.canvas.bounds.midX) < 1)
        #expect(abs(rect.midY - host.canvas.bounds.midY) < 1)
    }

    @Test func aDragDrawsWhereItWasMade() throws {
        let host = Host()
        host.drag(from: host.point(0.25, 0.25), to: host.point(0.75, 0.5))
        let box = try host.firstBox()
        #expect(host.marks.count == 1)
        #expect(isClose(box, CGRect(x: 0.25, y: 0.25, width: 0.5, height: 0.25)))
    }

    @Test func aDragOnAZoomedAndScrolledImageDrawsWhereItWasMade() throws {
        let host = Host()
        host.canvas.scrollView.zoomScale = 3
        host.canvas.scrollView.contentOffset = CGPoint(x: 250, y: 20)
        // Fixed view points: what is under them now is what must be marked.
        let (from, to) = (CGPoint(x: 100, y: 150), CGPoint(x: 200, y: 250))
        let expected = (host.canvas.imageView.convert(from, from: host.canvas), host.canvas.imageView.convert(to, from: host.canvas))
        let size = host.canvas.imageView.bounds.size
        host.drag(from: from, to: to)
        let box = try host.firstBox()
        #expect(isClose(box, CGRect(
            x: expected.0.x / size.width, y: expected.0.y / size.height,
            width: (expected.1.x - expected.0.x) / size.width, height: (expected.1.y - expected.0.y) / size.height
        )))
    }

    /// The overlay covers the scroll view, so recognizers left on that would
    /// never see a touch.
    @Test func bothZoomGesturesListenWhereTheTouchesLand() throws {
        let host = Host()
        let scrollView = host.canvas.scrollView
        let pinch = try #require(scrollView.pinchGestureRecognizer)
        for recognizer in [pinch, scrollView.panGestureRecognizer] {
            #expect(recognizer.view === host.canvas.drawRecognizer.view)
            #expect(!recognizer.allowedTouchTypes.contains(NSNumber(value: UITouch.TouchType.pencil.rawValue)))
        }
    }

    @Test func aTouchDownAloneDrawsNothing() {
        let host = Host(tool: .pen)
        host.tap(host.point(0.5, 0.5))
        #expect(host.marks.isEmpty)
    }

    // MARK: Which touches draw

    @Test func aSecondFingerCancelsAFingersStroke() {
        let host = Host(tool: .pen)
        let finger = FakeTouch(host.point(0.2, 0.2))
        host.down(finger)
        finger.point = host.point(0.6, 0.6)
        host.move(finger)
        host.down(FakeTouch(host.point(0.8, 0.8)))
        host.up(finger)
        #expect(host.marks.isEmpty)
    }

    @Test func twoFingersLandingTogetherDrawNothing() {
        let host = Host(tool: .pen)
        let (first, second) = (FakeTouch(host.point(0.2, 0.2)), FakeTouch(host.point(0.8, 0.8)))
        host.down(first, second)
        first.point = host.point(0.6, 0.6)
        host.move(first)
        host.up(first)
        #expect(host.marks.isEmpty)
    }

    @Test func aRestingPalmLeavesAPencilsStrokeAlone() {
        let host = Host(tool: .pen)
        let pencil = FakeTouch(host.point(0.2, 0.2), .pencil)
        host.down(pencil)
        pencil.point = host.point(0.4, 0.4)
        host.move(pencil)
        host.down(FakeTouch(host.point(0.8, 0.8)))
        #expect(host.canvas.scrollView.panGestureRecognizer.isEnabled == false)
        #expect(host.canvas.scrollView.pinchGestureRecognizer?.isEnabled == false)
        pencil.point = host.point(0.6, 0.6)
        host.move(pencil)
        host.up(pencil)
        #expect(host.marks.count == 1)
        #expect(host.canvas.scrollView.panGestureRecognizer.isEnabled)
    }

    @Test func aPencilTakesOverFromThePalmThatLandedFirst() throws {
        let host = Host()
        let palm = FakeTouch(host.point(0.9, 0.9))
        host.down(palm)
        palm.point = host.point(0.8, 0.9)
        host.move(palm)
        let pencil = FakeTouch(host.point(0.1, 0.1), .pencil)
        host.down(pencil)
        pencil.point = host.point(0.5, 0.5)
        host.move(pencil)
        host.up(pencil)
        let box = try host.firstBox()
        #expect(host.marks.count == 1)
        #expect(isClose(box, CGRect(x: 0.1, y: 0.1, width: 0.4, height: 0.4)))
    }

    /// UIKit gives no more touches to a recognizer that has failed or ended
    /// until every finger is up, and a palm may rest all along.
    private func stillListens(_ host: Host) -> Bool {
        [.possible, .began, .changed].contains(host.canvas.drawRecognizer.state)
    }

    @Test(arguments: [true, false])
    func aPencilDrawsPastAPalmThatLandedAsTwoTouches(together: Bool) throws {
        let host = Host()
        let (heel, side) = (FakeTouch(host.point(0.9, 0.9)), FakeTouch(host.point(0.8, 0.95)))
        if together {
            host.down(heel, side)
        } else {
            host.down(heel)
            host.down(side)
        }
        #expect(stillListens(host))
        for corner in [0.1, 0.2] {
            let pencil = FakeTouch(host.point(corner, 0.1), .pencil)
            host.down(pencil)
            pencil.point = host.point(corner + 0.4, 0.5)
            host.move(pencil)
            host.up(pencil)
            #expect(stillListens(host), "the palm still rests")
        }
        #expect(host.marks.count == 2)
        let box = try host.firstBox()
        #expect(isClose(box, CGRect(x: 0.1, y: 0.1, width: 0.4, height: 0.4)))

        host.up(heel)
        host.up(side)
        #expect(!stillListens(host))
        #expect(host.marks.count == 2)
    }

    @Test func aFingerPutBackDuringAZoomDrawsNothing() {
        let host = Host(tool: .pen)
        let (first, second) = (FakeTouch(host.point(0.2, 0.2)), FakeTouch(host.point(0.8, 0.8)))
        host.down(first, second)
        host.up(second)
        host.drag(from: host.point(0.8, 0.8), to: host.point(0.5, 0.5))
        #expect(host.marks.isEmpty)
        host.up(first)
        host.drag(from: host.point(0.8, 0.8), to: host.point(0.5, 0.5))
        #expect(host.marks.count == 1)
    }

    // MARK: Selecting

    @Test func draggingASelectedMarkMovesItAsOneStep() throws {
        let host = Host()
        host.drag(from: host.point(0.1, 0.1), to: host.point(0.4, 0.4))
        host.apply(.tool(.select))
        host.drag(from: host.point(0.1, 0.2), to: host.point(0.3, 0.4))
        let box = try host.firstBox()
        #expect(isClose(box, CGRect(x: 0.3, y: 0.3, width: 0.3, height: 0.3)))
        #expect(host.canvas.markMenu.isHidden == false)
        #expect(host.canvas.markMenu.editButton.isHidden)

        host.apply(.undo)
        let before = try host.firstBox()
        #expect(isClose(before, CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.3)))
    }

    @Test func theMenuStaysOnTheCanvasAndDeletes() {
        let host = Host()
        host.drag(from: host.point(0.02, 0.02), to: host.point(0.2, 0.98))
        host.apply(.tool(.select))
        host.tap(host.point(0.02, 0.5))
        #expect(host.canvas.bounds.contains(host.canvas.markMenu.frame))
        host.canvas.markMenu.deleteButton.sendActions(for: .primaryActionTriggered)
        #expect(host.marks.isEmpty)
        #expect(host.canvas.markMenu.isHidden)
    }

    @Test func theMenuIsAwayWhileTheCanvasTakesNoTouches() {
        let host = Host()
        host.drag(from: host.point(0.2, 0.2), to: host.point(0.6, 0.6))
        host.apply(.tool(.select))
        host.tap(host.point(0.2, 0.4))
        #expect(host.canvas.markMenu.isHidden == false)
        host.canvas.render(host.editing, isEnabled: false)
        #expect(host.canvas.markMenu.isHidden)
        host.canvas.render(host.editing, isEnabled: true)
        #expect(host.canvas.markMenu.isHidden == false)
    }

    // MARK: Text

    @Test func tappingElsewhereCommitsTextAndPlacesNoMore() throws {
        let host = Host(tool: .text)
        host.tap(host.point(0.2, 0.3))
        let entry = try #require(host.canvas.textEntry)
        entry.insertText("Too low")
        host.tap(host.point(0.8, 0.8))
        let text = try host.firstText()
        #expect(text == "Too low")
        #expect(host.canvas.textEntry == nil)
    }

    @Test func committingKeepsTextAnInputMethodIsStillComposing() throws {
        let host = Host(tool: .text)
        host.tap(host.point(0.2, 0.3))
        let entry = try #require(host.canvas.textEntry)
        entry.insertText("A")
        entry.setMarkedText("かな", selectedRange: NSRange(location: 2, length: 0))
        host.tap(host.point(0.8, 0.8))
        let text = try host.firstText()
        #expect(text == "Aかな")
    }

    @Test func aFingerZoomingWhileTypingKeepsTheTextOpen() {
        let host = Host(tool: .text)
        host.tap(host.point(0.2, 0.3))
        host.down(FakeTouch(host.point(0.7, 0.7)))
        host.down(FakeTouch(host.point(0.9, 0.9)))
        #expect(host.canvas.textEntry != nil)
    }

    @Test func theLineBeingTypedStaysOnTheCanvasWhenTheKeyboardShrinksIt() throws {
        let host = Host(pixelSize: CGSize(width: 300, height: 400), tool: .text)
        host.tap(host.point(0.2, 0.9))
        let entry = try #require(host.canvas.textEntry)
        entry.insertText("Low")
        host.canvas.frame.size.height = 150
        host.canvas.layoutIfNeeded()
        #expect(host.canvas.bounds.intersection(entry.frame).height >= entry.frame.height - 1)
    }

    @Test func finishingTextOnAZoomedImageStaysAtThatPlace() throws {
        let host = Host(tool: .text)
        let (canvas, scrollView) = (host.canvas, host.canvas.scrollView)
        scrollView.zoomScale = 3
        canvas.scrollViewDidEndZooming(scrollView, with: canvas.imageView, atScale: 3)
        scrollView.contentOffset = CGPoint(x: 400, y: 30)
        host.tap(CGPoint(x: 100, y: 150))
        try #require(canvas.textEntry).insertText("Low")
        canvas.layoutIfNeeded()
        func middle() -> CGPoint { canvas.viewport.normalized(CGPoint(x: canvas.bounds.midX, y: canvas.bounds.midY)) }
        let (before, width) = (middle(), canvas.viewport.imageRect.width)

        host.tap(CGPoint(x: 280, y: 380))
        canvas.layoutIfNeeded()
        #expect(canvas.textEntry == nil)
        // A hundredth of the image, as in `isClose`.
        #expect(abs(middle().x - before.x) < 0.01 && abs(middle().y - before.y) < 0.01)
        #expect(abs(canvas.viewport.imageRect.width - width) < 1, "still zoomed")
    }

    @Test func textCanBeReopenedFromItsMenu() throws {
        let host = Host(tool: .text)
        host.tap(host.point(0.2, 0.3))
        try #require(host.canvas.textEntry).insertText("Low")
        host.apply(.tool(.select))
        host.tap(host.point(0.23, 0.35))
        #expect(host.canvas.markMenu.editButton.isHidden == false)
        let selected = host.editing.selection
        #expect(selected != nil)
        host.canvas.markMenu.editButton.sendActions(for: .primaryActionTriggered)
        #expect(host.editing.textEntry?.markID == selected)
        #expect(host.canvas.textEntry?.text == "Low")
    }
}
