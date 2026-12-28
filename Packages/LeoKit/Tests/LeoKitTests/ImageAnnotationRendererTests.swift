import CoreGraphics
import Foundation
import Testing

@testable import LeoKit

struct ImageAnnotationRendererTests {
    private let size = CGSize(width: 400, height: 300)

    private func box(_ rect: CGRect, _ color: ImageAnnotationColor = .red) -> ImageMark {
        ImageMark(color: color, shape: .box(rect))
    }

    private func editing(_ marks: [ImageMark], size: CGSize? = nil) -> ImageAnnotationEditing {
        let annotation = marks.reduce(ImageAnnotation(pixelSize: size ?? self.size)) { $0.adding($1) }
        return ImageAnnotationEditing(annotation: annotation)
    }

    // MARK: Drawing

    @Test(arguments: [
        CGRect(x: 0, y: 0, width: 400, height: 300),
        CGRect(x: 20, y: 30, width: 200, height: 150),
        CGRect(x: -300, y: -200, width: 1200, height: 900),
    ])
    func aMarkCoversTheSameImagePositionAtAnyViewSize(imageRect: CGRect) throws {
        let viewport = ImageAnnotationViewport(pixelSize: size, imageRect: imageRect)
        let mark = box(CGRect(x: 0.4, y: 0.4, width: 0.3, height: 0.3))
        let canvas = try AnnotationCanvas(width: 400, height: 300)
        ImageAnnotationRenderer.draw([mark], viewport: viewport, in: canvas.context)

        let onEdge = viewport.view(CGPoint(x: 0.4, y: 0.55))
        let inside = viewport.view(CGPoint(x: 0.55, y: 0.55))
        #expect(canvas.isPainted(onEdge))
        #expect(!canvas.isPainted(inside))
    }

    @Test(arguments: [CGSize(width: 200, height: 150), CGSize(width: 1600, height: 1200)])
    func strokeWidthIsTheSameShareOfASmallAndALargeImage(size: CGSize) throws {
        let canvas = try AnnotationCanvas(width: Int(size.width), height: Int(size.height))
        let line = ImageMark(color: .red, shape: .pen([CGPoint(x: 0.1, y: 0.5), CGPoint(x: 0.9, y: 0.5)]))
        ImageAnnotationRenderer.draw([line], pixelSize: size, in: canvas.context)

        let painted = (0..<Int(size.height)).filter { canvas.isPainted(CGPoint(x: size.width / 2, y: Double($0) + 0.5)) }
        // About 0.9% of the side length; antialiasing moves the edge by a pixel.
        let share = Double(painted.count) / size.height
        #expect(share > 0.005 && share < 0.02)
    }

    @Test func drawingIsClippedToTheImage() throws {
        let canvas = try AnnotationCanvas(width: 400, height: 300)
        let viewport = ImageAnnotationViewport(pixelSize: size, imageRect: CGRect(x: 100, y: 50, width: 200, height: 150))
        ImageAnnotationRenderer.draw([box(CGRect(x: 0, y: 0, width: 1, height: 1))], viewport: viewport, in: canvas.context)
        #expect(canvas.isPainted(CGPoint(x: 100.5, y: 100)))
        #expect(!canvas.isPainted(CGPoint(x: 99, y: 100)))
    }

    @Test func textIsDrawnUprightInsideItsBounds() throws {
        let mark = ImageMark(color: .red, shape: .text("T", at: CGPoint(x: 0.4, y: 0.4)))
        let canvas = try AnnotationCanvas(width: 400, height: 300)
        ImageAnnotationRenderer.draw([mark], pixelSize: size, in: canvas.context)

        let bounds = ImageAnnotationRenderer.bounds(of: mark, pixelSize: size)
        let painted = canvas.paintedPoints()
        let frame = CGRect(x: bounds.minX * 400, y: bounds.minY * 300, width: bounds.width * 400, height: bounds.height * 300)
        #expect(!painted.isEmpty)
        #expect(painted.allSatisfy { frame.insetBy(dx: -1, dy: -1).contains($0) })
        // A "T" is widest at the top.
        let box = CGRect(enclosing: painted)
        let top = painted.filter { $0.y < box.minY + box.height / 4 }
        let bottom = painted.filter { $0.y > box.maxY - box.height / 4 }
        #expect(CGRect(enclosing: top).width > CGRect(enclosing: bottom).width)
    }

    @Test(arguments: ImageAnnotationColor.allCases)
    func theOutlineDiffersFromTheFill(color: ImageAnnotationColor) {
        #expect(color.outlineColor != color.cgColor)
    }

    // MARK: Text layout

    @Test(arguments: [
        CGSize(width: 400, height: 300), CGSize(width: 390, height: 6000), CGSize(width: 120, height: 90),
    ])
    func longTextNearTheCornerStaysInsideTheImage(size: CGSize) {
        let text = String(repeating: "a long remark ", count: 6) + String(repeating: "x", count: 60)
        let mark = ImageMark(color: .red, shape: .text(text, at: CGPoint(x: 1, y: 1)))
        let bounds = ImageAnnotationRenderer.bounds(of: mark, pixelSize: size)
        #expect(bounds.minX >= 0 && bounds.minY >= 0)
        #expect(bounds.maxX <= 1.0001 && bounds.maxY <= 1.0001)
        #expect(bounds.width * size.width <= ImageAnnotationRenderer.textWrapWidth(for: size) + ImageAnnotationRenderer.fontSize(for: size))
    }

    @Test func returnAddsALine() {
        func height(_ text: String) -> CGFloat {
            ImageAnnotationRenderer.bounds(of: ImageMark(color: .red, shape: .text(text, at: .zero)), pixelSize: size).height
        }
        #expect(height("one\ntwo") > height("one") * 1.5)
    }

    @Test func movingTextNeverReflowsItAndHasNoDeadZoneAtTheEdge() throws {
        let id = UUID()
        let text = "a remark long enough to wrap onto a second line of the image"
        let pushed = ImageAnnotation(pixelSize: size).adding(ImageMark(id: id, color: .red, shape: .text(text, at: CGPoint(x: 0.95, y: 0.2))))
        let before = ImageAnnotationRenderer.bounds(of: try #require(pushed.marks.first), pixelSize: size)
        let moved = pushed.moving(id, by: CGVector(dx: -0.01, dy: 0))
        let after = ImageAnnotationRenderer.bounds(of: try #require(moved.marks.first), pixelSize: size)
        #expect(after.size == before.size)
        #expect(abs((before.minX - after.minX) - 0.01) < 1e-9)
    }

    @Test func textCannotBeMovedOutOfTheImage() throws {
        let id = UUID()
        let start = ImageAnnotation(pixelSize: size).adding(ImageMark(id: id, color: .red, shape: .text("hi", at: CGPoint(x: 0.5, y: 0.5))))
        let moved = start.moving(id, by: CGVector(dx: 3, dy: 3))
        let bounds = ImageAnnotationRenderer.bounds(of: try #require(moved.marks.first), pixelSize: size)
        #expect(abs(bounds.maxX - 1) < 1e-9)
        #expect(abs(bounds.maxY - 1) < 1e-9)
    }

    // MARK: Selection

    @Test func theTopmostStrokeWins() {
        let lower = box(CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4))
        let upper = box(CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4), .blue)
        let picked = editing([lower, upper]).selecting(at: CGPoint(x: 0.2, y: 0.4), tolerance: 2)
        #expect(picked.selection == upper.id)
    }

    @Test func aBoxInteriorIsHitOnlyWhenNoStrokeIs() {
        let line = ImageMark(color: .red, shape: .pen([CGPoint(x: 0.3, y: 0.4), CGPoint(x: 0.5, y: 0.4)]))
        let cover = box(CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4))
        let editing = editing([line, cover])
        #expect(editing.selecting(at: CGPoint(x: 0.4, y: 0.4), tolerance: 2).selection == line.id)
        #expect(editing.selecting(at: CGPoint(x: 0.4, y: 0.5), tolerance: 2).selection == cover.id)
        #expect(editing.selecting(at: CGPoint(x: 0.9, y: 0.9), tolerance: 2).selection == nil)
    }

    @Test func arrowsAndTextCanBeSelected() {
        let arrow = ImageMark(color: .red, shape: .arrow(from: CGPoint(x: 0.1, y: 0.9), to: CGPoint(x: 0.4, y: 0.6)))
        let text = ImageMark(color: .red, shape: .text("Cut off", at: CGPoint(x: 0.5, y: 0.1)))
        let editing = editing([arrow, text])
        #expect(editing.selecting(at: CGPoint(x: 0.25, y: 0.75), tolerance: 2).selection == arrow.id)
        #expect(editing.selecting(at: CGPoint(x: 0.52, y: 0.13), tolerance: 2).selection == text.id)
    }

    @Test func aSelectionCanBeMovedDeletedAndEscaped() throws {
        let mark = box(CGRect(x: 0.2, y: 0.2, width: 0.2, height: 0.2))
        let selected = editing([mark]).picking(ImageAnnotationTool.select).selecting(at: CGPoint(x: 0.3, y: 0.3), tolerance: 2)

        #expect(selected.picking(ImageAnnotationColor.blue).annotation.marks == [mark])
        #expect(selected.deletingSelection().annotation.marks.isEmpty)
        #expect(selected.deletingSelection().selection == nil)
        #expect(selected.undoing().selection == nil)
        #expect(selected.movingSelection(by: CGVector(dx: 0.1, dy: 0)).annotation.marks.first?.shape != mark.shape)
        let cleared = try #require(selected.escaping(newID: UUID()))
        #expect(cleared.selection == nil)
        #expect(cleared.escaping(newID: UUID()) == nil)
    }

    @Test func escapeEndsTextEntryBeforeTheSelection() throws {
        let typing = editing([]).beginningText(at: CGPoint(x: 0.5, y: 0.5)).typing("hi")
        #expect(typing.selection == nil)
        #expect(try #require(typing.escaping(newID: UUID())).annotation.marks.count == 1)
    }
}
