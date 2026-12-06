import AppKit
import Combine

/// What the detail column needs to put the row in an IDE layout (step 13b).
@MainActor struct LeoIDEHosting {
    /// The window's docks: Files' containers, the IDE's main area, and the
    /// terminal column (`terminalDock.dropHost`) that becomes the Agent tab.
    let dock: LeoPaneDockController
    let placements: AnyPublisher<LeoIDEPlacement, Never>
    /// The window's toolbar height: side by side (1b) the drawer reaches
    /// the window's top, and its tab bar starts below the toolbar.
    let toolbarInset: LeoToolbarInset?
}

/// The drawer's width beside the editor in layout 1b. Pure.
enum LeoIDESplitMetrics {
    static let minimumPaneWidth: CGFloat = 320
    /// What the editor keeps beside the widest drawer.
    static let minimumEditorWidth: CGFloat = 360
    /// The drawer's share of the column until the user drags it.
    static let openingPaneShare: CGFloat = 0.36

    static func paneLimits(columnWidth: CGFloat) -> (min: CGFloat, max: CGFloat) {
        (minimumPaneWidth, max(minimumPaneWidth, columnWidth - minimumEditorWidth))
    }

    /// The width to give the drawer: the user's, else the opening share, within the limits.
    static func paneWidth(remembered: CGFloat?, columnWidth: CGFloat) -> CGFloat {
        let limits = paneLimits(columnWidth: columnWidth)
        return min(max(remembered ?? (columnWidth * openingPaneShare).rounded(), limits.min), limits.max)
    }
}

/// Who held the keyboard inside a view about to move, to give it back once
/// the view is in the window again (a view leaving its window loses first
/// responder on the way).
@MainActor struct LeoIDEFocusMemo {
    private let responder: NSView
    private let window: NSWindow

    /// Nil unless the window's first responder is `view` or inside it.
    init?(keyboardIn view: NSView) {
        guard let window = view.window, let responder = window.firstResponder as? NSView,
              responder.isDescendant(of: view) else { return nil }
        self.responder = responder
        self.window = window
    }

    func restore() {
        guard responder.window === window, window.firstResponder !== responder else { return }
        window.makeFirstResponder(responder)
    }
}
