import LeoKit
import UIKit

/// Draws the marks, and a dashed frame around the selected one, over an image
/// shown somewhere beneath.
final class ImageMarksOverlayView: UIView {
    struct Content: Equatable {
        let marks: [ImageMark]
        let viewport: ImageAnnotationViewport
        /// The selected mark's frame in this view, gap included.
        let selection: CGRect?
    }

    /// Between a mark and the frame around it.
    static let selectionGap: CGFloat = 4
    private static let selectionWidth: CGFloat = 2
    private static let selectionRadius: CGFloat = 4
    private static let dash: [CGFloat] = [6, 4]

    var content: Content? {
        didSet { if content != oldValue { setNeedsDisplay() } }
    }

    init() {
        super.init(frame: .zero)
        isOpaque = false
        backgroundColor = .clear
        contentMode = .redraw
        isMultipleTouchEnabled = true
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override func draw(_ rect: CGRect) {
        guard let content, let context = UIGraphicsGetCurrentContext() else { return }
        ImageAnnotationRenderer.draw(content.marks, viewport: content.viewport, in: context)
        guard let selection = content.selection else { return }
        let frame = UIBezierPath(roundedRect: selection, cornerRadius: Self.selectionRadius)
        frame.lineWidth = Self.selectionWidth
        // White under blue dashes reads on any image.
        UIColor.white.setStroke()
        frame.stroke()
        frame.setLineDash(Self.dash, count: Self.dash.count, phase: 0)
        UIColor.systemBlue.setStroke()
        frame.stroke()
    }
}
