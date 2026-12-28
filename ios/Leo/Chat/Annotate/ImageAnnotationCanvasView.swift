import LeoFeatures
import LeoKit
import UIKit

/// The image being annotated. The scroll view holds only the image; an overlay
/// fixed above it draws the marks at screen sharpness and takes every touch.
/// One finger or Pencil draws, two fingers zoom and pan.
final class ImageAnnotationCanvasView: UIView, UIScrollViewDelegate {
    /// How far from a mark a tap still selects it.
    private static let selectionTolerance: CGFloat = 22
    /// Movement (points) that makes a touch with the Select tool a drag.
    private static let dragThreshold: CGFloat = 4
    private static let minimumMaximumZoom: CGFloat = 4
    private static let menuGap: CGFloat = 10
    private static let edgeMargin: CGFloat = 8
    /// The id of a mark while it is being drawn; the finished one gets its own.
    private static let previewID = UUID()

    let scrollView = UIScrollView()
    let imageView = UIImageView()
    let drawRecognizer = ImageDrawGestureRecognizer()
    let markMenu = ImageMarkMenuView()
    private(set) var textEntry: ImageAnnotationTextEntryView?
    var onEdit: (ImageAnnotator.Edit) -> Void = { _ in }

    private let overlay = ImageMarksOverlayView()
    private var editing: ImageAnnotationEditing
    /// The marks as they will be if the touch in progress ends now.
    private var preview: ImageAnnotationEditing?
    /// The image fits the canvas until the user zooms; then resizing the
    /// canvas (the keyboard, a rotation) keeps their zoom.
    private var isFitted = true
    private var laidOutSize = CGSize.zero
    /// The image has to be laid out again though the canvas kept its size.
    private var needsRefit = false
    private var isEnabled = false

    init(editing: ImageAnnotationEditing) {
        self.editing = editing
        super.init(frame: .zero)
        clipsToBounds = true
        scrollView.delegate = self
        scrollView.showsHorizontalScrollIndicator = false
        scrollView.showsVerticalScrollIndicator = false
        scrollView.contentInsetAdjustmentBehavior = .never
        scrollView.scrollsToTop = false
        // A zoom bounce animates the image without reporting it, which would
        // leave the marks behind.
        scrollView.bouncesZoom = false
        imageView.contentMode = .scaleToFill
        imageView.layer.minificationFilter = .trilinear
        scrollView.addSubview(imageView)
        addSubview(scrollView)
        addSubview(overlay)
        markMenu.isHidden = true
        markMenu.onEdit = { [weak self] in
            guard let self, let id = self.editing.selection else { return }
            onEdit(.editText(id))
        }
        markMenu.onDelete = { [weak self] in self?.onEdit(.deleteSelection) }
        addSubview(markMenu)

        overlay.isAccessibilityElement = true
        overlay.accessibilityTraits = .allowsDirectInteraction
        overlay.accessibilityIdentifier = "chat.annotate.canvas"
        drawRecognizer.onChange = { [weak self] in self?.touchChanged($0) }
        overlay.addGestureRecognizer(drawRecognizer)
        scrollView.panGestureRecognizer.minimumNumberOfTouches = 2
        // A scroll view has no pinch recognizer until it can zoom; `layoutImage`
        // sets the real limit.
        scrollView.maximumZoomScale = Self.minimumMaximumZoom
        // Pencils draw; they never pan or zoom.
        let fingers = [NSNumber(value: UITouch.TouchType.direct.rawValue), NSNumber(value: UITouch.TouchType.indirectPointer.rawValue)]
        for recognizer in zoomRecognizers {
            recognizer.allowedTouchTypes = fingers
            overlay.addGestureRecognizer(recognizer)
        }
        isUserInteractionEnabled = false
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    private var zoomRecognizers: [UIGestureRecognizer] {
        [scrollView.panGestureRecognizer] + [scrollView.pinchGestureRecognizer].compactMap { $0 }
    }

    private var pixelSize: CGSize { editing.annotation.pixelSize }

    /// Where the image is now, in the canvas's coordinates.
    var viewport: ImageAnnotationViewport {
        ImageAnnotationViewport(pixelSize: pixelSize, imageRect: scrollView.convert(imageView.frame, to: self))
    }

    func setImage(_ image: CGImage) {
        imageView.image = UIImage(cgImage: image)
        updateInteraction()
    }

    func render(_ editing: ImageAnnotationEditing, isEnabled: Bool) {
        self.isEnabled = isEnabled
        updateInteraction()
        self.editing = editing
        preview = nil
        overlay.accessibilityLabel = String(localized: "Image with \(editing.annotation.marks.count) marks")
        syncTextEntry()
        redraw()
    }

    private func updateInteraction() {
        isUserInteractionEnabled = isEnabled && imageView.image != nil
    }

    // MARK: Layout

    override func layoutSubviews() {
        super.layoutSubviews()
        guard needsRefit || bounds.size != laidOutSize, bounds.width > 0, bounds.height > 0 else { return }
        // What was in the middle stays there.
        let center = viewport.normalized(CGPoint(x: laidOutSize.width / 2, y: laidOutSize.height / 2))
        laidOutSize = bounds.size
        needsRefit = false
        // The keyboard resizes the canvas inside its own animation. The image
        // and its marks have to move as one, so neither animates.
        UIView.performWithoutAnimation {
            scrollView.frame = bounds
            overlay.frame = bounds
            layoutImage(around: center)
        }
    }

    /// Fits the image, or keeps the size it is shown at while the user has
    /// zoomed or is typing on it.
    private func layoutImage(around center: CGPoint) {
        guard pixelSize.width > 0, pixelSize.height > 0 else { return }
        let shownWidth = imageView.frame.width
        let scale = min(bounds.width / pixelSize.width, bounds.height / pixelSize.height)
        let fitted = CGSize(width: pixelSize.width * scale, height: pixelSize.height * scale)

        scrollView.zoomScale = 1
        scrollView.minimumZoomScale = 1
        // A very tall screenshot fits as a thin strip, so its limit counts from filling the width.
        scrollView.maximumZoomScale = Self.minimumMaximumZoom * max(bounds.width / fitted.width, 1)
        imageView.frame = CGRect(origin: .zero, size: fitted)
        scrollView.contentSize = fitted
        if !isFitted || textEntry != nil, shownWidth > 0 {
            scrollView.zoomScale = min(max(shownWidth / fitted.width, 1), scrollView.maximumZoomScale)
        }
        centerContent()
        let shown = scrollView.contentSize
        scrollTo(CGPoint(x: center.x * shown.width - bounds.width / 2, y: center.y * shown.height - bounds.height / 2))
        revealTextEntry()
        redraw()
    }

    /// Keeps an image smaller than the canvas in its middle.
    private func centerContent() {
        let content = scrollView.contentSize
        let inset = CGSize(width: max(0, (bounds.width - content.width) / 2), height: max(0, (bounds.height - content.height) / 2))
        scrollView.contentInset = UIEdgeInsets(top: inset.height, left: inset.width, bottom: inset.height, right: inset.width)
    }

    private func scrollTo(_ offset: CGPoint) {
        let inset = scrollView.contentInset
        let content = scrollView.contentSize
        scrollView.contentOffset = CGPoint(
            x: max(-inset.left, min(offset.x, content.width + inset.right - bounds.width)),
            y: max(-inset.top, min(offset.y, content.height + inset.bottom - bounds.height))
        )
    }

    /// Redraws the marks and moves what floats over them to where the image is.
    private func redraw() {
        let shown = preview ?? editing
        overlay.content = ImageMarksOverlayView.Content(marks: shown.visibleMarks, viewport: viewport, selection: selectionFrame(in: shown))
        if let entry = editing.textEntry { textEntry?.show(entry, viewport: viewport) }
        placeMenu()
    }

    private func selectionFrame(in editing: ImageAnnotationEditing) -> CGRect? {
        guard let mark = editing.annotation.marks.first(where: { $0.id == editing.selection }) else { return nil }
        let bounds = ImageAnnotationRenderer.bounds(of: mark, pixelSize: pixelSize)
        let (from, to) = (viewport.view(bounds.origin), viewport.view(CGPoint(x: bounds.maxX, y: bounds.maxY)))
        return CGRect(x: from.x, y: from.y, width: to.x - from.x, height: to.y - from.y)
            .insetBy(dx: -ImageMarksOverlayView.selectionGap, dy: -ImageMarksOverlayView.selectionGap)
    }

    /// Above the selected mark, or below it when there is no room; hidden
    /// while the mark is being dragged or the canvas takes no touches.
    private func placeMenu() {
        guard isEnabled, preview == nil, let id = editing.selection, let frame = selectionFrame(in: editing) else {
            markMenu.isHidden = true
            return
        }
        let mark = editing.annotation.marks.first { $0.id == id }
        if case .text? = mark?.shape { markMenu.offersEdit = true } else { markMenu.offersEdit = false }
        let size = markMenu.systemLayoutSizeFitting(UIView.layoutFittingCompressedSize)
        let above = frame.minY - Self.menuGap - size.height
        let below = frame.maxY + Self.menuGap
        let lowest = bounds.height - Self.edgeMargin - size.height
        let y = above >= Self.edgeMargin ? above : min(below, lowest)
        let x = min(max(frame.midX - size.width / 2, Self.edgeMargin), bounds.width - Self.edgeMargin - size.width)
        markMenu.frame = CGRect(origin: CGPoint(x: x, y: max(y, Self.edgeMargin)), size: size)
        markMenu.isHidden = false
    }

    // MARK: Text entry

    private func syncTextEntry() {
        guard let entry = editing.textEntry else {
            guard let old = textEntry else { return }
            textEntry = nil
            old.onType = { _ in }
            old.resignFirstResponder()
            old.removeFromSuperview()
            // Fit again in the same layout pass that takes the keyboard away.
            needsRefit = true
            setNeedsLayout()
            return
        }
        if let textEntry {
            textEntry.show(entry, viewport: viewport)
            revealTextEntry()
            return
        }
        let view = ImageAnnotationTextEntryView()
        view.onType = { [weak self] in self?.onEdit(.type($0)) }
        textEntry = view
        addSubview(view)
        view.show(entry, viewport: viewport)
        view.becomeFirstResponder()
    }

    /// Scrolls the image so the line being typed is on the canvas, which ends
    /// above the keyboard.
    private func revealTextEntry() {
        guard let textEntry, let entry = editing.textEntry else { return }
        textEntry.show(entry, viewport: viewport)
        let caret = textEntry.selectedTextRange.map { textEntry.caretRect(for: $0.end) } ?? textEntry.bounds
        guard caret.minY.isFinite, caret.height.isFinite else { return }
        let line = textEntry.convert(caret, to: self).insetBy(dx: -Self.edgeMargin, dy: -Self.edgeMargin)
        let dx = max(line.maxX - bounds.maxX, 0) + min(line.minX - bounds.minX, 0)
        let dy = max(line.maxY - bounds.maxY, 0) + min(line.minY - bounds.minY, 0)
        guard dx != 0 || dy != 0 else { return }
        scrollTo(CGPoint(x: scrollView.contentOffset.x + dx, y: scrollView.contentOffset.y + dy))
        textEntry.show(entry, viewport: viewport)
    }

    // MARK: Touches

    private func touchChanged(_ change: ImageDrawGestureRecognizer.Change) {
        // A palm may rest while the Pencil draws; it must not move the image.
        let allowsZoom = !drawRecognizer.isPencilStroke
        for recognizer in zoomRecognizers where recognizer.isEnabled != allowsZoom { recognizer.isEnabled = allowsZoom }
        switch change {
        case .cancelled:
            preview = nil
        case .moved(let points):
            let edits = edits(for: points)
            preview = edits.isEmpty ? nil : edits.reduce(editing) { $1.applied(to: $0) { Self.previewID } }
        case .ended(let points):
            let edits = edits(for: points, isEnded: true)
            preview = nil
            textEntry?.finishComposing()
            edits.forEach(onEdit)
        }
        redraw()
    }

    /// What a touch along `points` does with the current tool.
    private func edits(for points: [CGPoint], isEnded: Bool = false) -> [ImageAnnotator.Edit] {
        guard let first = points.first, let last = points.last else { return [] }
        // While text is being typed, a tap elsewhere only finishes it.
        if editing.textEntry != nil { return isEnded ? [.commitText] : [] }
        let viewport = viewport
        let (from, to) = (viewport.normalized(first), viewport.normalized(last))
        let tolerance = viewport.pixels(Self.selectionTolerance)
        switch editing.tool {
        case .pen: return [.draw(.pen(points.map(viewport.normalized)))]
        case .arrow: return [.draw(.arrow(from: from, to: to))]
        case .box: return [.draw(.box(CGRect(x: min(from.x, to.x), y: min(from.y, to.y), width: abs(to.x - from.x), height: abs(to.y - from.y))))]
        case .select:
            let select = ImageAnnotator.Edit.select(at: from, tolerance: tolerance)
            guard hypot(last.x - first.x, last.y - first.y) >= Self.dragThreshold else { return [select] }
            return [select, .moveSelection(by: CGVector(dx: to.x - from.x, dy: to.y - from.y))]
        case .text:
            guard isEnded else { return [] }
            let hit = editing.selecting(at: to, tolerance: 0)
            if let mark = hit.annotation.marks.first(where: { $0.id == hit.selection }), case .text = mark.shape { return [.editText(mark.id)] }
            return [.beginText(at: to)]
        }
    }

    // MARK: UIScrollViewDelegate

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { imageView }

    func scrollViewDidScroll(_ scrollView: UIScrollView) { redraw() }

    func scrollViewDidZoom(_ scrollView: UIScrollView) {
        centerContent()
        redraw()
    }

    func scrollViewDidEndZooming(_ scrollView: UIScrollView, with view: UIView?, atScale scale: CGFloat) {
        isFitted = scale <= scrollView.minimumZoomScale + 0.01
    }
}
