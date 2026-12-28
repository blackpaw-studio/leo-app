import CoreGraphics
import Foundation
import Testing

@testable import LeoKit

struct ImageAnnotationEditingTests {
    private let size = CGSize(width: 400, height: 300)
    private let rect = ImageMark.Shape.box(CGRect(x: 0.1, y: 0.1, width: 0.3, height: 0.3))
    private var fresh: ImageAnnotationEditing { ImageAnnotationEditing(annotation: ImageAnnotation(pixelSize: size)) }

    private func typed(_ text: String, into editing: ImageAnnotationEditing? = nil) -> ImageAnnotationEditing {
        (editing ?? fresh).beginningText(at: CGPoint(x: 0.2, y: 0.2)).typing(text)
    }

    @Test func startsWithARedPen() {
        #expect(fresh.tool == .pen)
        #expect(fresh.color == .red)
        #expect(!fresh.canFinish)
        #expect(!fresh.hasUnsavedMarks)
    }

    @Test func aColorChangeAffectsNewMarksOnly() {
        let id = UUID()
        let editing = fresh.adding(rect, id: id).picking(.blue).adding(rect, id: UUID())
        #expect(editing.annotation.marks.map(\.color) == [.red, .blue])
    }

    @Test func aColorChangeAffectsTheTextBeingTyped() {
        let editing = typed("hi").picking(ImageAnnotationColor.green).committingText(newID: UUID())
        #expect(editing.annotation.marks.map(\.color) == [.green])
    }

    @Test func blankNewTextAddsNothing() {
        let editing = typed("  \n ").committingText(newID: UUID())
        #expect(editing.annotation.marks.isEmpty)
        #expect(editing.textEntry == nil)
        #expect(!editing.annotation.canUndo)
    }

    @Test func reEditingTextToBlankRemovesTheMark() {
        let id = UUID()
        let editing = typed("hi").committingText(newID: id).editingText(of: id).typing(" ")
        #expect(!editing.canFinish)
        #expect(editing.committingText(newID: UUID()).annotation.marks.isEmpty)
    }

    @Test func reEditingKeepsTheMarkAndItsColor() throws {
        let id = UUID()
        let editing = typed("hi").committingText(newID: id).picking(.blue).editingText(of: id)
        #expect(editing.textEntry?.text == "hi")
        #expect(editing.visibleMarks.isEmpty)
        let committed = editing.typing("bye").committingText(newID: UUID())
        let mark = try #require(committed.annotation.marks.first)
        #expect(mark.id == id)
        #expect(mark.color == .red)
        #expect(committed.annotation.marks.count == 1)
    }

    @Test func undoCommitsTypedTextFirst() {
        let undone = typed("hi", into: fresh.adding(rect, id: UUID())).undoing()
        #expect(undone.textEntry == nil)
        #expect(undone.annotation.marks.count == 1)
        #expect(undone.redoing().annotation.marks.count == 2)
    }

    @Test func typedTextCountsBeforeItIsCommitted() {
        let editing = typed("hi")
        #expect(editing.canFinish)
        #expect(editing.hasUnsavedMarks)
        #expect(!typed(" ").canFinish)
        #expect(!typed(" ").hasUnsavedMarks)
    }

    @Test func otherActionsEndTextEntryWithoutLosingIt() {
        #expect(typed("hi").picking(ImageAnnotationTool.arrow).annotation.marks.count == 1)
        #expect(typed("hi").adding(rect, id: UUID()).annotation.marks.count == 2)
        #expect(typed("hi").beginningText(at: .zero).annotation.marks.count == 1)
        let cleared = typed("hi").clearingAll()
        #expect(cleared.annotation.marks.isEmpty)
        #expect(cleared.undoing().annotation.marks.count == 1)
    }

    @Test func aClickWithoutADragDrawsNothing() {
        let point = CGPoint(x: 0.5, y: 0.5)
        let editing = fresh
            .adding(.pen([point]), id: UUID())
            .adding(.arrow(from: point, to: point), id: UUID())
            .adding(.box(CGRect(origin: point, size: .zero)), id: UUID())
        #expect(editing.annotation.marks.isEmpty)
        #expect(!editing.annotation.canUndo)
    }

    @Test func aBoxDraggedBackwardsIsTheSameBox() throws {
        let editing = fresh.adding(.box(CGRect(x: 0.6, y: 0.6, width: -0.4, height: -0.2)), id: UUID())
        guard case .box(let box) = try #require(editing.annotation.marks.first).shape else { Issue.record("not a box"); return }
        #expect(box.width > 0 && box.height > 0)
        #expect(abs(box.minX - 0.2) < 1e-9)
    }

    @Test func escapeEndsTextEntryThenReportsNothingLeft() throws {
        let ended = try #require(typed("hi").escaping(newID: UUID()))
        #expect(ended.textEntry == nil)
        #expect(ended.annotation.marks.count == 1)
        #expect(ended.escaping(newID: UUID()) == nil)
    }

    @Test func reopeningAndUndoingBackHaveNoUnsavedMarks() {
        let saved = fresh.adding(rect, id: UUID()).annotation
        let reopened = ImageAnnotationEditing(annotation: saved)
        #expect(!reopened.hasUnsavedMarks)
        #expect(reopened.canFinish)
        let changed = reopened.adding(rect, id: UUID())
        #expect(changed.hasUnsavedMarks)
        #expect(!changed.undoing().hasUnsavedMarks)
    }
}
