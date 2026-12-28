import CoreGraphics
import Foundation
import Testing

@testable import LeoKit

struct ImageAnnotationTests {
    private let size = CGSize(width: 400, height: 300)

    private func box(_ id: UUID = UUID(), _ rect: CGRect = CGRect(x: 0.1, y: 0.1, width: 0.2, height: 0.2)) -> ImageMark {
        ImageMark(id: id, color: .red, shape: .box(rect))
    }

    @Test func eachEditIsOneUndoStep() {
        let first = box()
        let second = box(UUID(), CGRect(x: 0.5, y: 0.5, width: 0.2, height: 0.2))
        let added = ImageAnnotation(pixelSize: size).adding(first).adding(second)
        let edited = added.moving(first.id, by: CGVector(dx: 0.1, dy: 0)).removing(second.id)

        #expect(edited.undoing().marks.map(\.id) == [first.id, second.id])
        #expect(edited.undoing().undoing().marks == added.marks)
        #expect(edited.undoing().undoing().undoing().undoing().marks.isEmpty)
        #expect(edited.undoing().undoing().redoing().redoing().marks == edited.marks)
    }

    @Test func aNewEditClearsRedo() {
        let undone = ImageAnnotation(pixelSize: size).adding(box()).undoing()
        #expect(undone.canRedo)
        #expect(!undone.adding(box()).canRedo)
    }

    @Test func clearAllCanBeUndone() {
        let annotation = ImageAnnotation(pixelSize: size).adding(box()).adding(box())
        let cleared = annotation.clearingAll()
        #expect(cleared.marks.isEmpty)
        #expect(cleared.undoing().marks == annotation.marks)
    }

    @Test func editsThatChangeNothingAreNotUndoSteps() {
        let empty = ImageAnnotation(pixelSize: size)
        #expect(!empty.clearingAll().canUndo)
        #expect(!empty.removing(UUID()).canUndo)
        #expect(!empty.moving(UUID(), by: CGVector(dx: 0.5, dy: 0)).canUndo)
        let mark = box()
        let added = empty.adding(mark)
        #expect(added.replacing(mark) == added)
        #expect(added.moving(mark.id, by: .zero) == added)
    }

    @Test func aMoveStaysInsideTheImage() throws {
        let mark = box()
        let moved = ImageAnnotation(pixelSize: size).adding(mark).moving(mark.id, by: CGVector(dx: 5, dy: -5))
        guard case .box(let rect) = try #require(moved.marks.first).shape else { Issue.record("not a box"); return }
        #expect(abs(rect.maxX - 1) < 1e-9)
        #expect(abs(rect.minY) < 1e-9)
        #expect(abs(rect.width - 0.2) < 1e-9)
    }

    @Test func pointsDrawnPastTheEdgeAreKeptInside() throws {
        let mark = ImageMark(color: .red, shape: .arrow(from: CGPoint(x: -0.2, y: 0.5), to: CGPoint(x: 1.4, y: 2)))
        let annotation = ImageAnnotation(pixelSize: size).adding(mark)
        #expect(try #require(annotation.marks.first).shape == .arrow(from: CGPoint(x: 0, y: 0.5), to: CGPoint(x: 1, y: 1)))
    }

    @Test(arguments: [
        CGRect(x: 0, y: 0, width: 400, height: 300),
        CGRect(x: 37, y: 112, width: 200, height: 150),
        CGRect(x: -500, y: -260, width: 1600, height: 1200),
    ])
    func viewportRoundTripsBetweenViewAndImage(rect: CGRect) {
        let viewport = ImageAnnotationViewport(pixelSize: size, imageRect: rect)
        let point = CGPoint(x: 123, y: 45)
        let back = viewport.view(viewport.normalized(point))
        #expect(abs(back.x - point.x) < 1e-9)
        #expect(abs(back.y - point.y) < 1e-9)
        #expect(viewport.normalized(CGPoint(x: rect.midX, y: rect.midY)) == CGPoint(x: 0.5, y: 0.5))
        #expect(abs(viewport.pixels(rect.width) - size.width) < 1e-9)
    }
}
