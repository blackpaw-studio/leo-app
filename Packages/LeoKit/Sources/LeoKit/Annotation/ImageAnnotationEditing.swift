import CoreGraphics
import Foundation

/// The editor's whole state: the annotation plus tool, color, selection and
/// the text being typed. Every action returns a new value. Any action other
/// than `typing` and picking a color commits the typed text first.
public struct ImageAnnotationEditing: Equatable, Sendable {
    public struct TextEntry: Equatable, Sendable {
        /// The mark being re-edited, or nil for new text.
        public let markID: UUID?
        public let origin: CGPoint
        public let text: String
        public let color: ImageAnnotationColor
    }

    public private(set) var annotation: ImageAnnotation
    public private(set) var tool: ImageAnnotationTool = .pen
    public private(set) var color: ImageAnnotationColor = .red
    public private(set) var selection: UUID?
    public private(set) var textEntry: TextEntry?
    private let openingMarks: [ImageMark]

    public init(annotation: ImageAnnotation) {
        self.annotation = annotation
        openingMarks = annotation.marks
    }

    /// Whether leaving now would lose something done in this editor.
    public var hasUnsavedMarks: Bool {
        committingText(newID: UUID()).annotation.marks != openingMarks
    }

    /// Whether there is anything to add or send.
    public var canFinish: Bool {
        !committingText(newID: UUID()).annotation.marks.isEmpty
    }

    /// The marks to draw: all but the text mark currently in the text view.
    public var visibleMarks: [ImageMark] {
        annotation.marks.filter { $0.id != textEntry?.markID }
    }

    public func picking(_ tool: ImageAnnotationTool) -> Self {
        var next = committingText(newID: UUID())
        next.tool = tool
        if tool != .select { next.selection = nil }
        return next
    }

    /// Affects new marks and the text being typed, never a selected mark.
    public func picking(_ color: ImageAnnotationColor) -> Self {
        var next = self
        next.color = color
        next.textEntry = textEntry.map {
            TextEntry(markID: $0.markID, origin: $0.origin, text: $0.text, color: color)
        }
        return next
    }

    /// A shape too small to be a drag, or blank text, adds nothing.
    public func adding(_ shape: ImageMark.Shape, id: UUID) -> Self {
        var next = committingText(newID: UUID())
        let clamped = shape.clampedToImage
        guard isVisible(clamped) else { return next }
        next.annotation = next.annotation.adding(ImageMark(id: id, color: color, shape: clamped))
        next.selection = nil
        return next
    }

    public func beginningText(at point: CGPoint) -> Self {
        var next = committingText(newID: UUID())
        next.selection = nil
        next.textEntry = TextEntry(markID: nil, origin: point.clampedToUnit, text: "", color: next.color)
        return next
    }

    public func editingText(of id: UUID) -> Self {
        var next = committingText(newID: UUID())
        guard let mark = next.annotation.marks.first(where: { $0.id == id }),
              case .text(let text, let origin) = mark.shape else { return next }
        next.selection = nil
        next.textEntry = TextEntry(markID: id, origin: origin, text: text, color: mark.color)
        return next
    }

    public func typing(_ text: String) -> Self {
        var next = self
        next.textEntry = textEntry.map {
            TextEntry(markID: $0.markID, origin: $0.origin, text: text, color: $0.color)
        }
        return next
    }

    /// Ends text entry. Blank text adds nothing, and removes a re-edited mark.
    public func committingText(newID: UUID) -> Self {
        guard let entry = textEntry else { return self }
        var next = self
        next.textEntry = nil
        let text = String(entry.text.reversed().drop(while: \.isWhitespace).reversed())
        let mark = ImageMark(id: entry.markID ?? newID, color: entry.color, shape: .text(text, at: entry.origin))
        if text.isEmpty {
            if let id = entry.markID { next.annotation = annotation.removing(id) }
        } else {
            next.annotation = entry.markID == nil ? annotation.adding(mark) : annotation.replacing(mark)
        }
        return next
    }

    /// Selects the mark at an image-normalized point, or nothing. `tolerance`
    /// is in image pixels.
    public func selecting(at point: CGPoint, tolerance: CGFloat) -> Self {
        var next = committingText(newID: UUID())
        next.selection = ImageAnnotationRenderer.mark(at: point, tolerance: tolerance, in: next.annotation)
        return next
    }

    public func movingSelection(by vector: CGVector) -> Self {
        var next = committingText(newID: UUID())
        guard let selection = next.selection else { return next }
        next.annotation = next.annotation.moving(selection, by: vector)
        return next
    }

    public func deletingSelection() -> Self {
        var next = committingText(newID: UUID())
        guard let selection = next.selection else { return next }
        next.annotation = next.annotation.removing(selection)
        next.selection = nil
        return next
    }

    public func undoing() -> Self {
        var next = committingText(newID: UUID())
        next.annotation = next.annotation.undoing()
        return next.droppingStaleSelection()
    }

    public func redoing() -> Self {
        var next = committingText(newID: UUID())
        next.annotation = next.annotation.redoing()
        return next.droppingStaleSelection()
    }

    public func clearingAll() -> Self {
        var next = committingText(newID: UUID())
        next.annotation = next.annotation.clearingAll()
        next.selection = nil
        return next
    }

    /// Escape ends text entry, then the selection. nil: there is nothing left
    /// to end, so the caller cancels the editor.
    public func escaping(newID: UUID) -> Self? {
        if textEntry != nil { return committingText(newID: newID) }
        guard selection != nil else { return nil }
        var next = self
        next.selection = nil
        return next
    }

    private func droppingStaleSelection() -> Self {
        var next = self
        if !annotation.marks.contains(where: { $0.id == selection }) { next.selection = nil }
        return next
    }

    /// Whether a drawn shape is big enough to show: half a stroke or more.
    private func isVisible(_ shape: ImageMark.Shape) -> Bool {
        if case .text(let text, _) = shape {
            return !text.allSatisfy(\.isWhitespace)
        }
        let size = annotation.pixelSize
        let extent = shape.extent
        let longest = max(extent.width * size.width, extent.height * size.height)
        return longest >= ImageAnnotationMetrics(pixelSize: size).penWidth / 2
    }
}
