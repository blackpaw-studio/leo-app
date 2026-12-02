import AppKit
import SwiftUI

/// What a row, tile or header drags, who owns its presses, and what the
/// list's own selection did on a click (an agent row's only: the list never
/// selects a tile or a header).
struct LeoSidebarDragSource {
    let controller: LeoSidebarDragController
    let item: LeoSidebarDragItem
    var selectInList: (() -> Void)?
}

/// Hands a row's, tile's or header's presses to `LeoSidebarDragController`:
/// it drags the item, and a click goes to `click` (an agent row's click, as
/// `LeoRowClickCatcher` would report it; a header's collapse toggle) and the
/// list's selection. It takes no part in hit testing and is hidden from
/// accessibility (the menus' "Move to Section", Move Up and Move Down are
/// that path).
struct LeoSidebarDragHandle: NSViewRepresentable {
    let source: LeoSidebarDragSource
    /// The click: the release's modifiers and click count.
    let click: (NSEvent.ModifierFlags, Int) -> Void
    /// The row's click region (see `LeoRowClickCatcher`): a press on the
    /// chevron stays the chevron's.
    var trailingExclusion: CGFloat = 0
    var trailingExclusionHeight: CGFloat = .infinity

    func makeNSView(context: Context) -> LeoSidebarDragHandleView { LeoSidebarDragHandleView() }

    func updateNSView(_ view: LeoSidebarDragHandleView, context: Context) {
        view.item = source.item
        view.region = LeoRowClickRegion(trailingExclusion: trailingExclusion, trailingExclusionHeight: trailingExclusionHeight)
        view.isEnabled = context.environment.isEnabled
        view.onClick = { [click, selectInList = source.selectInList] modifiers, count in
            click(modifiers, count)
            selectInList?()
        }
        view.controller = source.controller
    }
}

final class LeoSidebarDragHandleView: NSView {
    var item: LeoSidebarDragItem?
    var region = LeoRowClickRegion()
    var isEnabled = true
    var onClick: (NSEvent.ModifierFlags, Int) -> Void = { _, _ in }
    weak var controller: LeoSidebarDragController? {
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

    /// Whether a press `event` lands on this view's click region. Not while
    /// the window shows a sheet or the app runs a modal window: the sidebar
    /// is blocked then, and the press is theirs.
    func takesPress(_ event: NSEvent) -> Bool {
        isEnabled && item != nil && window?.attachedSheet == nil && NSApp.modalWindow == nil
            && leoRowContains(event, region: region)
    }

    /// Where this is in its window, to pick the innermost of nested handles.
    var frameInWindow: CGRect { convert(bounds, to: nil) }

    /// A press the controller owned ended as a click on this row. The list
    /// never saw the mouse-down, so this does what it did: bring the window
    /// forward (not on a ⌘-click, which leaves it where it is) and focus the
    /// list, so arrow keys move from the clicked row.
    func performClick(_ click: LeoSidebarDragGesture.Click) {
        guard let window else { return }
        if !click.modifiers.contains(.command) {
            if !NSApp.isActive { NSApp.activate(ignoringOtherApps: true) }
            if !window.isKeyWindow { window.makeKeyAndOrderFront(nil) }
        }
        if let list = ancestor(NSTableView.self), window.firstResponder !== list {
            window.makeFirstResponder(list)
        }
        onClick(click.modifiers, click.count)
    }

    /// The row as drawn now, slightly see-through. Rendered from the list
    /// row's layer: `cacheDisplay` leaves SwiftUI's text out.
    func dragImage() -> NSImage {
        let size = bounds.size
        let image = NSImage(size: size)
        guard let source = ancestor(NSTableRowView.self) ?? superview, let layer = source.layer,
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

    private func ancestor<View: NSView>(_ type: View.Type) -> View? {
        var view = superview
        while let current = view {
            if let match = current as? View { return match }
            view = current.superview
        }
        return nil
    }
}
