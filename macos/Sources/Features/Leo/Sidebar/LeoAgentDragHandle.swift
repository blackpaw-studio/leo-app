import AppKit
import SwiftUI

/// What an agent row or tile drags, and who starts the drag.
struct LeoAgentDragSource {
    let controller: LeoAgentDragController
    let dragged: LeoSectionDrop.Dragged
}

/// Marks an agent row or tile as a drag source for `LeoAgentDragController`.
/// Passive, like `LeoRowClickCatcher`: it takes no part in hit testing and is
/// hidden from accessibility ("Move to Section" in the menus is that path).
struct LeoAgentDragHandle: NSViewRepresentable {
    let source: LeoAgentDragSource
    /// The row's click region (see `LeoRowClickCatcher`): a press on the
    /// chevron stays the chevron's.
    var trailingExclusion: CGFloat = 0
    var trailingExclusionHeight: CGFloat = .infinity

    func makeNSView(context: Context) -> LeoAgentDragHandleView { LeoAgentDragHandleView() }

    func updateNSView(_ view: LeoAgentDragHandleView, context: Context) {
        view.dragged = source.dragged
        view.region = LeoRowClickRegion(trailingExclusion: trailingExclusion, trailingExclusionHeight: trailingExclusionHeight)
        view.isEnabled = context.environment.isEnabled
        view.controller = source.controller
    }
}

final class LeoAgentDragHandleView: NSView {
    var dragged: LeoSectionDrop.Dragged?
    var region = LeoRowClickRegion()
    var isEnabled = true
    weak var controller: LeoAgentDragController? {
        didSet {
            guard controller !== oldValue else { return }
            oldValue?.unregister(self)
            registerIfShown()
        }
    }

    /// How opaque the row's image is while it's dragged.
    private static let dragImageAlpha: CGFloat = 0.85

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func isAccessibilityElement() -> Bool { false }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil { controller?.unregister(self) } else { registerIfShown() }
    }

    private func registerIfShown() {
        guard window != nil else { return }
        controller?.register(self)
    }

    /// Whether a press `event` lands on this row's click region.
    func takesPress(_ event: NSEvent) -> Bool {
        isEnabled && dragged != nil && leoRowContains(event, region: region)
    }

    /// The row as drawn now, slightly see-through. Rendered from the list
    /// row's layer: `cacheDisplay` leaves SwiftUI's text out.
    func dragImage() -> NSImage {
        let size = bounds.size
        let image = NSImage(size: size)
        guard let source = enclosingTableRowView ?? superview, let layer = source.layer,
              let snapshot = Self.render(layer, rect: convert(bounds, to: source), isFlipped: source.isFlipped,
                                         scale: window?.backingScaleFactor ?? 2) else { return image }
        image.lockFocus()
        NSImage(cgImage: snapshot, size: size).draw(in: NSRect(origin: .zero, size: size), from: .zero,
                                                     operation: .sourceOver, fraction: Self.dragImageAlpha)
        image.unlockFocus()
        return image
    }

    /// `rect` of `layer` (in its view's coordinates) as a bitmap.
    private static func render(_ layer: CALayer, rect: NSRect, isFlipped: Bool, scale: CGFloat) -> CGImage? {
        let width = Int((rect.width * scale).rounded(.up)), height = Int((rect.height * scale).rounded(.up))
        guard width > 0, height > 0,
              let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { return nil }
        context.scaleBy(x: scale, y: scale)
        if isFlipped {
            context.translateBy(x: 0, y: rect.height)
            context.scaleBy(x: 1, y: -1)
        }
        context.translateBy(x: -rect.minX, y: -rect.minY)
        layer.render(in: context)
        return context.makeImage()
    }

    private var enclosingTableRowView: NSTableRowView? {
        var view = superview
        while let current = view {
            if let row = current as? NSTableRowView { return row }
            view = current.superview
        }
        return nil
    }
}
