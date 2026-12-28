import AppKit
import LeoKit

/// Draws the marks over the image and turns mouse and keyboard input into
/// edits. A stroke or move in progress lives here and joins the model on
/// mouse up. Keys come through the responder chain, with no monitor, so an
/// input method gets Escape first and a terminal beside the editor keeps its own.
final class LeoImageAnnotationOverlayView: NSView, NSMenuItemValidation {
    private enum Drag {
        /// A pen, arrow or box being drawn, in normalized points.
        case drawing([CGPoint])
        /// The selected mark being dragged from a normalized point.
        case moving(from: CGPoint, by: CGVector)
        /// Text goes here on mouse up.
        case placingText(CGPoint)
        /// The click that ended text entry does nothing else.
        case ignored
    }

    /// How near a click has to be to a mark, in view points.
    private static let hitTolerance: CGFloat = 6
    /// Movement under this is a click, not a move, in view points.
    private static let moveSlop: CGFloat = 3
    private static let outlineGap: CGFloat = 4

    var imageRect: () -> CGRect = { .zero }
    var forwardScroll: (NSEvent) -> Void = { _ in }
    var forwardMagnify: (NSEvent) -> Void = { _ in }

    private let model: LeoImageAnnotatorModel
    private var drag: Drag?
    private(set) var textEntry: LeoImageAnnotationTextEntry?
    private let selectionBar = LeoImageAnnotationSelectionBar()

    init(model: LeoImageAnnotatorModel) {
        self.model = model
        super.init(frame: .zero)
        selectionBar.isHidden = true
        selectionBar.onEdit = { [weak self] in self?.editSelectedText() }
        selectionBar.onDelete = { [weak self] in self?.edit { $0.deletingSelection() } }
        addSubview(selectionBar)
        setAccessibilityElement(true)
        setAccessibilityRole(.group)
        setAccessibilityLabel("Image to Annotate")
    }

    required init?(coder: NSCoder) { nil }

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }

    private var viewport: ImageAnnotationViewport {
        ImageAnnotationViewport(pixelSize: model.editing.annotation.pixelSize, imageRect: imageRect())
    }

    /// Edits, then shows the result now rather than on SwiftUI's next pass.
    private func edit(_ change: (ImageAnnotationEditing) -> ImageAnnotationEditing) {
        model.edit(change)
        let hadKeys = textEntry != nil && window?.firstResponder === textEntry
        refresh()
        if hadKeys, textEntry == nil { window?.makeFirstResponder(self) }
    }

    /// Shows the model as it is now.
    func refresh() {
        syncTextEntry()
        placeSelectionBar()
        window?.invalidateCursorRects(for: self)
        needsDisplay = true
    }

    /// The model changed elsewhere (the bars). A tool picked while typing ends
    /// the text, and the canvas then keeps the keyboard.
    func modelChanged() {
        let hadKeys = textEntry != nil && window?.firstResponder === textEntry
        refresh()
        guard hadKeys, textEntry == nil else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, let window, window.firstResponder === window else { return }
            takeFocus()
        }
    }

    /// The image moved or was zoomed under the overlay.
    func viewportChanged() { refresh() }

    func takeFocus() { window?.makeFirstResponder(textEntry ?? self) }

    // MARK: Drawing

    /// The editing state as dragged so far.
    private var shownEditing: ImageAnnotationEditing {
        guard case .moving(_, let delta) = drag else { return model.editing }
        return model.editing.movingSelection(by: delta)
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let context = NSGraphicsContext.current?.cgContext else { return }
        let viewport = viewport, editing = shownEditing
        NSColor.separatorColor.setStroke()
        NSBezierPath(rect: viewport.imageRect.insetBy(dx: -0.5, dy: -0.5)).stroke()

        let inProgress = drawnShape.map { ImageMark(id: UUID(), color: editing.color, shape: $0) }
        ImageAnnotationRenderer.draw(editing.visibleMarks + [inProgress].compactMap { $0 }, viewport: viewport, in: context)
        if let outline = selectionOutline(of: editing) ?? textEntry?.textFrame.insetBy(dx: -Self.outlineGap, dy: -Self.outlineGap) {
            drawOutline(outline)
        }
    }

    private func drawOutline(_ rect: CGRect) {
        let path = NSBezierPath(roundedRect: rect, xRadius: 3, yRadius: 3)
        path.lineWidth = 1.5
        // White under the dashes keeps them visible on a blue or dark image.
        NSColor.white.withAlphaComponent(0.8).setStroke()
        path.stroke()
        path.setLineDash([5, 4], count: 2, phase: 0)
        NSColor.controlAccentColor.setStroke()
        path.stroke()
    }

    private func selectionOutline(of editing: ImageAnnotationEditing) -> CGRect? {
        guard let mark = Self.selectedMark(in: editing) else { return nil }
        return viewRect(ImageAnnotationRenderer.bounds(of: mark, pixelSize: editing.annotation.pixelSize))
            .insetBy(dx: -Self.outlineGap, dy: -Self.outlineGap)
    }

    private func viewRect(_ normalized: CGRect) -> CGRect {
        let viewport = viewport
        let origin = viewport.view(normalized.origin)
        let end = viewport.view(CGPoint(x: normalized.maxX, y: normalized.maxY))
        return CGRect(x: origin.x, y: origin.y, width: end.x - origin.x, height: end.y - origin.y)
    }

    private static func selectedMark(in editing: ImageAnnotationEditing) -> ImageMark? {
        editing.annotation.marks.first { $0.id == editing.selection }
    }

    // MARK: Mouse

    override func mouseDown(with event: NSEvent) {
        guard !model.isBusy else { return }
        if textEntry != nil {
            commitText()
            drag = .ignored
            return
        }
        window?.makeFirstResponder(self)
        let point = normalized(event)
        switch model.editing.tool {
        case .pen, .arrow, .box: drag = .drawing([point])
        case .text: drag = .placingText(point)
        case .select:
            let tolerance = viewport.pixels(Self.hitTolerance)
            edit { $0.selecting(at: viewport.normalized(location(event)), tolerance: tolerance) }
            if event.clickCount == 2, editSelectedText() {
                drag = .ignored
            } else {
                drag = model.editing.selection == nil ? .ignored : .moving(from: point, by: .zero)
            }
            placeSelectionBar()
        }
    }

    override func mouseDragged(with event: NSEvent) {
        let point = normalized(event)
        switch drag {
        case .drawing(let points):
            drag = .drawing(points + [point])
        case .moving(let start, _):
            let isMove = hypot(
                (point.x - start.x) * viewport.imageRect.width, (point.y - start.y) * viewport.imageRect.height) >= Self.moveSlop
            drag = .moving(from: start, by: isMove ? CGVector(dx: point.x - start.x, dy: point.y - start.y) : .zero)
        case .placingText, .ignored, nil: return
        }
        placeSelectionBar()
        needsDisplay = true
    }

    override func mouseUp(with event: NSEvent) {
        let ended = drag, shape = drawnShape
        drag = nil
        switch ended {
        case .drawing:
            // Too small to be a drag adds nothing.
            if let shape { edit { $0.adding(shape, id: UUID()) } }
        case .moving(_, let delta) where delta != .zero:
            edit { $0.movingSelection(by: delta) }
        case .placingText(let point):
            // The click marks the middle of the first line.
            let size = model.editing.annotation.pixelSize
            let halfLine = ImageAnnotationRenderer.fontSize(for: size) * 0.6 / max(size.height, 1)
            edit { $0.beginningText(at: CGPoint(x: point.x, y: point.y - halfLine)) }
            takeFocus()
        case .moving, .ignored, nil: refresh()
        }
    }

    override func scrollWheel(with event: NSEvent) { forwardScroll(event) }
    override func magnify(with event: NSEvent) { forwardMagnify(event) }
    override func smartMagnify(with event: NSEvent) { forwardMagnify(event) }

    override func resetCursorRects() {
        let cursor: NSCursor = switch model.editing.tool {
        case .select: .arrow
        case .pen, .arrow, .box: .crosshair
        case .text: .iBeam
        }
        addCursorRect(imageRect().intersection(bounds), cursor: cursor)
    }

    private func location(_ event: NSEvent) -> CGPoint { convert(event.locationInWindow, from: nil) }

    /// Where on the image, held to its edges.
    private func normalized(_ event: NSEvent) -> CGPoint {
        let point = viewport.normalized(location(event))
        return CGPoint(x: min(max(point.x, 0), 1), y: min(max(point.y, 0), 1))
    }

    private var drawnShape: ImageMark.Shape? {
        guard case .drawing(let points) = drag, let start = points.first, let end = points.last else { return nil }
        return switch model.editing.tool {
        case .pen: .pen(points)
        case .arrow: .arrow(from: start, to: end)
        case .box: .box(CGRect(
            x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y)))
        case .select, .text: nil
        }
    }

    // MARK: Keyboard

    override func keyDown(with event: NSEvent) { interpretKeyEvents([event]) }

    /// Only these keys mean anything on the canvas. The rest, arrows
    /// included, stop here instead of reaching the views around it.
    override func doCommand(by selector: Selector) {
        switch selector {
        case #selector(cancelOperation(_:)): escape()
        case #selector(deleteBackward(_:)), #selector(deleteForward(_:)): edit { $0.deletingSelection() }
        case #selector(insertTab(_:)): window?.selectKeyView(following: self)
        case #selector(insertBacktab(_:)): window?.selectKeyView(preceding: self)
        default: break
        }
    }

    private func escape() {
        if drag != nil {
            drag = nil
        } else {
            model.escape()
        }
        refresh()
    }

    @objc func undo(_ sender: Any?) { edit { $0.undoing() } }
    @objc func redo(_ sender: Any?) { edit { $0.redoing() } }

    func validateMenuItem(_ item: NSMenuItem) -> Bool {
        switch item.action {
        case #selector(undo(_:)): !model.isBusy && model.editing.annotation.canUndo
        case #selector(redo(_:)): !model.isBusy && model.editing.annotation.canRedo
        default: true
        }
    }

    // MARK: Text entry

    /// Ends text entry, keeping what an input method is still composing.
    private func commitText() {
        edit { $0.committingText(newID: UUID()) }
    }

    @discardableResult
    private func editSelectedText() -> Bool {
        guard let mark = Self.selectedMark(in: model.editing), case .text = mark.shape else { return false }
        edit { $0.editingText(of: mark.id) }
        takeFocus()
        return true
    }

    private func syncTextEntry() {
        guard let entry = model.editing.textEntry else {
            let ended = textEntry
            textEntry = nil
            ended?.finishComposing()
            ended?.removeFromSuperview()
            return
        }
        let view = textEntry ?? makeTextEntry()
        view.show(entry, pixelSize: model.editing.annotation.pixelSize, viewport: viewport)
    }

    private func makeTextEntry() -> LeoImageAnnotationTextEntry {
        let view = LeoImageAnnotationTextEntry()
        view.onType = { [weak self] text in
            self?.edit { $0.typing(text) }
        }
        view.onEscape = { [weak self] in
            self?.edit { $0.escaping(newID: UUID()) ?? $0 }
        }
        view.onResign = { [weak self, weak view] in
            // Once focus has settled: a view leaving the window (its agent was
            // switched away) also resigns, and that keeps the entry open.
            DispatchQueue.main.async {
                guard let self, let view, view === self.textEntry, let window = view.window,
                      window.firstResponder !== view else { return }
                self.commitText()
            }
        }
        addSubview(view)
        textEntry = view
        return view
    }

    // MARK: Selection

    private func placeSelectionBar() {
        guard drag == nil, let mark = Self.selectedMark(in: model.editing), let outline = selectionOutline(of: model.editing) else {
            selectionBar.isHidden = true
            return
        }
        if case .text = mark.shape { selectionBar.offersEdit = true } else { selectionBar.offersEdit = false }
        selectionBar.isHidden = false
        let pixelSize = model.editing.annotation.pixelSize
        let others = model.editing.annotation.marks.filter { $0.id != mark.id }
            .map { viewRect(ImageAnnotationRenderer.bounds(of: $0, pixelSize: pixelSize)) }
        selectionBar.frame = LeoImageAnnotationSelectionBar.frame(
            size: selectionBar.size, beside: outline, in: bounds, avoiding: others)
    }
}
