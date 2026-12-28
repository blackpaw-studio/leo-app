import AppKit
import LeoKit
import SwiftUI

/// The image and the marks on it. The scroll view holds only the image; a
/// fixed overlay above it draws the marks and takes the mouse and keys, so
/// marks stay sharp at any zoom.
final class LeoImageAnnotationCanvasView: NSView {
    /// Clear space around an image that fits.
    private static let margin: CGFloat = 8
    private static let maximumMagnification: CGFloat = 16

    let scrollView = NSScrollView()
    let overlay: LeoImageAnnotationOverlayView
    private let imageView: LeoImageLayerView
    private var zoom = LeoImageZoom()
    private var focusRequest = 0
    /// Asked for the keys and hasn't taken them yet.
    private var isFocusPending = false

    init(model: LeoImageAnnotatorModel, image: CGImage) {
        overlay = LeoImageAnnotationOverlayView(model: model)
        imageView = LeoImageLayerView(image: image)
        super.init(frame: .zero)
        build(pixelSize: model.editing.annotation.pixelSize)
    }

    required init?(coder: NSCoder) { nil }

    deinit { NotificationCenter.default.removeObserver(self) }

    /// The model changed outside the canvas, or something asks for the keys.
    func update(focusRequest: Int) {
        overlay.modelChanged()
        guard focusRequest != self.focusRequest else { return }
        self.focusRequest = focusRequest
        isFocusPending = true
        takePendingFocus()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        takePendingFocus()
    }

    /// Not during a SwiftUI update. A new canvas may not be in its window by
    /// then either; the request waits for it.
    private func takePendingFocus() {
        guard isFocusPending else { return }
        DispatchQueue.main.async { [weak self] in
            guard let self, isFocusPending, window != nil else { return }
            isFocusPending = false
            overlay.takeFocus()
        }
    }

    // MARK: Zoom

    override func layout() {
        super.layout()
        refit()
        overlay.viewportChanged()
    }

    /// Zooms like a pinch; the image then stops following the view's size.
    func setMagnification(_ magnification: CGFloat) {
        zoom = zoom.pinched()
        scrollView.magnification = magnification
    }

    /// The whole view's size, not the clip's: scrollers coming and going must
    /// not change the fit that decides whether they show.
    private var fitMagnification: CGFloat {
        LeoImageZoom.fitMagnification(
            image: imageView.frame.size, viewport: bounds.insetBy(dx: Self.margin, dy: Self.margin).size)
    }

    private func refit() {
        let fit = fitMagnification
        scrollView.minMagnification = fit
        if zoom.mode == .manual, scrollView.magnification > fit { return }
        zoom = LeoImageZoom()
        if scrollView.magnification != fit { scrollView.magnification = fit }
    }

    @objc private func scrolled(_ notification: Notification) { overlay.viewportChanged() }

    private func build(pixelSize: CGSize) {
        imageView.frame = CGRect(origin: .zero, size: pixelSize)
        scrollView.contentView = LeoCenteringClipView()
        scrollView.documentView = imageView
        scrollView.allowsMagnification = true
        scrollView.maxMagnification = Self.maximumMagnification
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = true
        scrollView.autohidesScrollers = true
        scrollView.scrollerStyle = .overlay
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .leoAnnotationCanvas
        scrollView.contentView.postsBoundsChangedNotifications = true
        NotificationCenter.default.addObserver(
            self, selector: #selector(scrolled), name: NSView.boundsDidChangeNotification, object: scrollView.contentView)

        overlay.imageRect = { [weak self] in
            guard let self else { return .zero }
            return overlay.convert(imageView.bounds, from: imageView)
        }
        overlay.forwardScroll = { [weak self] in self?.scrollView.scrollWheel(with: $0) }
        overlay.forwardMagnify = { [weak self] event in
            guard let self else { return }
            zoom = zoom.pinched()
            if event.type == .smartMagnify {
                scrollView.smartMagnify(with: event)
            } else {
                scrollView.magnify(with: event)
            }
        }
        for view in [scrollView, overlay] {
            view.frame = bounds
            view.autoresizingMask = [.width, .height]
            addSubview(view)
        }
    }
}

extension NSColor {
    /// What shows around the image: a step away from the bars and from most
    /// images, in both appearances.
    static let leoAnnotationCanvas = NSColor(name: "leoAnnotationCanvas") { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 0.1, alpha: 1) : NSColor(white: 0.89, alpha: 1)
    }
}

/// Shows an image as its layer's contents, so a zoomed-in large image never
/// allocates a drawing surface of its own size.
private final class LeoImageLayerView: NSView {
    private let image: CGImage

    init(image: CGImage) {
        self.image = image
        super.init(frame: .zero)
        wantsLayer = true
        layerContentsRedrawPolicy = .onSetNeedsDisplay
    }

    required init?(coder: NSCoder) { nil }

    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        layer?.contents = image
        layer?.contentsGravity = .resize
        // Shrinking a big screenshot with plain linear filtering breaks up its text.
        layer?.minificationFilter = .trilinear
    }
}

struct LeoImageAnnotationCanvas: NSViewRepresentable {
    @ObservedObject var model: LeoImageAnnotatorModel
    let image: CGImage
    /// Changes whenever the canvas should take the keyboard.
    let focusRequest: Int

    func makeNSView(context: Context) -> LeoImageAnnotationCanvasView {
        LeoImageAnnotationCanvasView(model: model, image: image)
    }

    func updateNSView(_ view: LeoImageAnnotationCanvasView, context: Context) {
        view.update(focusRequest: focusRequest)
    }
}
