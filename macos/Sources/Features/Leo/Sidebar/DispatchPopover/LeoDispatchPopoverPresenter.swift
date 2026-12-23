import AppKit

/// Puts the dispatch popover on screen beside an agent. A seam: the
/// controller's tests show nothing.
@MainActor protocol LeoDispatchPopoverPresenting: AnyObject {
    /// The popover's frame in screen coordinates; nil while closed.
    var frame: CGRect? { get }
    var window: NSWindow? { get }
    /// Whether the content is now on screen beside `anchor`.
    func show(_ content: NSViewController, from anchor: NSView) -> Bool
    func close()
    /// The content's size changed while it was on screen.
    func contentResized()
}

extension LeoDispatchPopoverPresenting {
    func contentResized() {}
}

/// A popover drawn in a panel that can never be key, so a click in it leaves
/// the keyboard with the terminal. `NSPopover` becomes key when clicked.
@MainActor final class LeoDispatchPanelPresenter: LeoDispatchPopoverPresenting {
    private var panel: LeoDispatchPanel?
    private var container: LeoDispatchPanelContainer?
    private weak var anchor: NSView?

    var window: NSWindow? { panel }

    var frame: CGRect? { panel?.frame }

    func show(_ content: NSViewController, from anchor: NSView) -> Bool {
        close()
        guard let parent = anchor.window, parent.isVisible, !anchor.visibleRect.isEmpty else { return false }
        let panel = LeoDispatchPanel()
        panel.appearance = parent.effectiveAppearance
        let container = LeoDispatchPanelContainer(content: content)
        panel.contentViewController = container
        (self.panel, self.container, self.anchor) = (panel, container, anchor)
        place()
        parent.addChildWindow(panel, ordered: .above)
        return true
    }

    func close() {
        guard let panel else { return }
        panel.parent?.removeChildWindow(panel)
        panel.orderOut(nil)
        panel.contentViewController = nil
        (self.panel, container) = (nil, nil)
    }

    /// A turn later: the report comes in the middle of SwiftUI's layout.
    func contentResized() {
        DispatchQueue.main.async { [weak self] in self?.place() }
    }

    /// Fits the panel to its content, beside the anchor.
    private func place() {
        guard let panel, let container, let anchor, let parent = anchor.window, let screen = parent.screen ?? .main
        else { return }
        let beside = parent.convertToScreen(anchor.convert(anchor.bounds, to: nil))
        let content = container.contentSize
        let size = CGSize(width: content.width + LeoDispatchPanelContainer.arrowDepth, height: content.height)
        let frame = LeoDispatchPanelPlacement.frame(size: size, beside: beside, in: screen.visibleFrame)
        panel.setFrame(frame, display: false)
        container.draw(size: frame.size, arrowOnLeft: frame.minX >= beside.maxX, arrowAt: beside.midY - frame.minY)
        panel.invalidateShadow()
    }
}

private final class LeoDispatchPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isReleasedWhenClosed = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
    }
}

/// The popover material, cut to a rounded rectangle with an arrow at the agent.
@MainActor private final class LeoDispatchPanelContainer: NSViewController {
    static let arrowDepth: CGFloat = 8
    private static let arrowHeight: CGFloat = 16
    private static let cornerRadius: CGFloat = 10

    private let content: NSViewController
    private let effect = NSVisualEffectView()

    var contentSize: CGSize {
        let preferred = content.preferredContentSize
        return preferred.width > 0 && preferred.height > 0 ? preferred : content.view.fittingSize
    }

    init(content: NSViewController) {
        self.content = content
        super.init(nibName: nil, bundle: nil)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    override func loadView() {
        effect.material = .popover
        effect.state = .active
        addChild(content)
        effect.addSubview(content.view)
        view = effect
    }

    /// `arrowAt` is the height, from the bottom, that the arrow points to.
    func draw(size: CGSize, arrowOnLeft: Bool, arrowAt: CGFloat) {
        content.view.frame = CGRect(
            x: arrowOnLeft ? Self.arrowDepth : 0, y: 0, width: size.width - Self.arrowDepth, height: size.height)
        let clearance = Self.cornerRadius + Self.arrowHeight / 2
        let tip = max(clearance, min(arrowAt, size.height - clearance))
        effect.maskImage = NSImage(size: size, flipped: false) { bounds in
            let depth = Self.arrowDepth
            let body = CGRect(x: arrowOnLeft ? depth : 0, y: 0, width: bounds.width - depth, height: bounds.height)
            NSBezierPath(roundedRect: body, xRadius: Self.cornerRadius, yRadius: Self.cornerRadius).fill()
            let base = arrowOnLeft ? depth : bounds.width - depth
            let arrow = NSBezierPath()
            arrow.move(to: CGPoint(x: arrowOnLeft ? 0 : bounds.width, y: tip))
            arrow.line(to: CGPoint(x: base, y: tip + Self.arrowHeight / 2))
            arrow.line(to: CGPoint(x: base, y: tip - Self.arrowHeight / 2))
            arrow.close()
            arrow.fill()
            return true
        }
    }
}
