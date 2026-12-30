import Foundation
import Cocoa
import SwiftUI
import Combine
import GhosttyKit

/// A classic, tabbed terminal experience.
class TerminalController: BaseTerminalController, TabGroupCloseCoordinator.Controller {
    // MARK: Leo
    private(set) var leoSession: LeoWindowSession?
    /// True from `leoNewPlaceholderWindow` until `GhosttyAttachContentHost.
    /// fillPlaceholder` successfully replaces the empty tree, or forever for
    /// a placeholder the user never fills. Distinguishes "this window was
    /// deliberately created empty and is showing `LeoPlaceholderView`" from
    /// "this window's last surface just closed" for `surfaceTreeDidChange`'s
    /// empty-tree-closes-window guard below -- only the former should skip
    /// the close; the latter must close exactly like upstream always has.
    private(set) var leoIsUnfilledPlaceholder = false
    /// B-057: whether the window has ever shown a terminal. A start screen
    /// its last terminal row left behind isn't a new window: filling it
    /// again keeps the window's size and undo, and never discards it.
    private(set) var leoHasShownContent = false
    /// B-093: the window's initial presentation ran (it was shown, or
    /// would have been had the app not been hidden), and it has since
    /// closed. `LeoWindowPresence` reads them for a hidden app, whose
    /// windows all read `isVisible == false`.
    private(set) var leoInitialPresentationRan = false
    private(set) var leoWindowDidClose = false
    /// B-141: whether the app is hidden, which `isLeoWindowShown` reads.
    /// Injected so tests drive the hidden branch through this controller;
    /// production reads `NSApp.isHidden`.
    var leoAppIsHidden: @MainActor () -> Bool = { NSApp.isHidden }
    /// B-070: the title a new window loads with -- the config's `title`,
    /// else the nib's "👻 Leo" -- which a start screen reads.
    ///
    /// Captured once, in `windowDidLoad` (B-081): a config reload that
    /// changes `title` doesn't reach an open window's start screen, only
    /// windows made after it. That matches upstream: `TerminalWindow`
    /// applies the configured title to the window once, as it loads; after
    /// that only a surface retitles it (the core resends a reloaded
    /// `title` to each surface), and a start screen has none.
    private var leoStartTitle: String?

    /// Intercepts the `new_split` core action. B-333: a terminal row's
    /// layout splits as a Ghostty tab does, straight into a new shell from
    /// `config` (the inherited one: the pane's working directory), which
    /// joins the row's layout. Otherwise, if this window has a Leo session
    /// and a non-empty tree, the split is routed to the agent picker
    /// instead of being created directly (`leoCreateSplit` below is the
    /// committed path the picker uses once a choice is made). An empty
    /// tree can't be split from (there's no `oldView`), so that case is
    /// treated as a `.placeholder` request instead.
    override func newSplit(
        at oldView: Ghostty.SurfaceView,
        direction: SplitTree<Ghostty.SurfaceView>.NewDirection,
        baseConfig config: Ghostty.SurfaceConfiguration? = nil
    ) -> Ghostty.SurfaceView? {
        if let leoSession, !surfaceTree.isEmpty, leoSession.splitsIntoShell() {
            guard let view = super.newSplit(at: oldView, direction: direction, baseConfig: config) else { return nil }
            leoSession.registerSplitShell(view)
            return view
        }
        guard let leoSession, let leoRuntime = (NSApp.delegate as? AppDelegate)?.leoRuntime else {
            return super.newSplit(at: oldView, direction: direction, baseConfig: config)
        }
        guard !surfaceTree.isEmpty else {
            leoRuntime.routeNewSurface(.placeholder, origin: leoSession.id, inheritedConfig: config)
            return nil
        }
        leoRuntime.routeNewSurface(
            .split(leoSplitDirection(for: direction)),
            origin: leoSession.id,
            sourceSurface: oldView.id,
            inheritedConfig: config
        )
        return nil
    }

    /// The committed split-creation path: bypasses the picker interception
    /// above. Called only by `GhosttyAttachContentHost.openSplit` once the
    /// picker has resolved a `.split` request.
    func leoCreateSplit(
        at oldView: Ghostty.SurfaceView,
        direction: SplitTree<Ghostty.SurfaceView>.NewDirection,
        baseConfig config: Ghostty.SurfaceConfiguration?
    ) -> Ghostty.SurfaceView? {
        super.newSplit(at: oldView, direction: direction, baseConfig: config)
    }

    /// Creates an empty-tree "placeholder" window: mirrors
    /// `newWindow(_:withBaseConfig:withParent:)` above (fullscreen and
    /// background-opacity inheritance, cascade, activation) but with an
    /// empty surface tree, and registers only a minimal "close if still
    /// empty" undo (`leoRegisterCloseOnUndoIfEmpty` below) instead of that
    /// factory's `baseConfig`-recreating redo, which makes no sense for a
    /// window with no surface -- `leoRegisterFilledPlaceholderUndo` (below)
    /// replaces it once the placeholder actually has content.
    static func leoNewPlaceholderWindow(_ ghostty: Ghostty.App, withParent explicitParent: NSWindow? = nil) -> TerminalController {
        let c = TerminalController.init(ghostty, withSurfaceTree: .init(), leoIsPlaceholder: true)

        let parent: NSWindow? = explicitParent ?? preferredParent?.window
        if let parentController = parent?.windowController as? TerminalController {
            c.isBackgroundOpaque = parentController.isBackgroundOpaque
        }

        if let parent, parent.styleMask.contains(.fullScreen) {
            c.toggleFullscreen(mode: .native)
        } else if let fullscreenMode = ghostty.config.windowFullscreen {
            switch fullscreenMode {
            case .native:
                c.toggleFullscreen(mode: .native)
            case .nonNative, .nonNativeVisibleMenu, .nonNativePaddedNotch:
                DispatchQueue.main.async {
                    c.toggleFullscreen(mode: fullscreenMode)
                }
            }
        }

        c.scheduleInitialPresentation {
            c.showWindowSafely(self)
            if let window = c.window, !window.styleMask.contains(.fullScreen) {
                let hasFixedPos = c.derivedConfig.windowPositionX != nil && c.derivedConfig.windowPositionY != nil
                DispatchQueue.main.async {
                    applyCascade(to: window, hasFixedPos: hasFixedPos)
                }
            }
            NSApp.activate(ignoringOtherApps: true)
        }

        c.leoRegisterCloseOnUndoIfEmpty()
        return c
    }

    /// The window shows a terminal again (B-057): an empty tree from here
    /// on closes it as usual.
    func leoMarkFilled() {
        leoIsUnfilledPlaceholder = false
        leoHasShownContent = true
    }

    /// B-057: the window's last terminal row closed. The window keeps its
    /// sidebar and panes and shows the start screen, as a new one does --
    /// with nothing to undo back into it (B-071).
    func leoShowStartScreen() {
        leoClearToStartScreen()
        leoForgetContentUndo()
    }

    /// The start screen, keeping the window's undo: B-110's move of the
    /// window's last pane to another window, whose own undo puts it back.
    func leoClearToStartScreen() {
        leoIsUnfilledPlaceholder = true
        surfaceTree = .init()
        // As `TerminalView` would if it reported a nil focus: the closed
        // shell's title and proxy icon go with it, and the window reads as
        // a new one does (B-070).
        focusedSurfaceDidChange(to: nil)
        pwdDidChange(to: nil)
    }

    override var titleWithNoSurface: String { leoStartTitle ?? super.titleWithNoSurface }

    /// Registers a minimal undo action for a just-created empty placeholder
    /// window: undo just closes it, guarded to no-op if it was since
    /// filled (in which case `leoRegisterFilledPlaceholderUndo` has already
    /// replaced this registration). No redo -- recreating an empty window
    /// on redo isn't useful.
    private func leoRegisterCloseOnUndoIfEmpty() {
        guard let undoManager else { return }
        undoManager.setActionName("New Window")
        undoManager.registerUndo(withTarget: self, expiresAfter: undoExpiration) { target in
            guard target.surfaceTree.isEmpty else { return }
            undoManager.disableUndoRegistration { target.closeWindow(nil) }
        }
    }

    /// Called by `GhosttyAttachContentHost.fillPlaceholder` once a placeholder
    /// window's empty tree has been replaced with a real surface. Replaces
    /// whatever undo action is currently registered (the "close if still
    /// empty" one above) with a normal "New Window" undo/redo pair for the
    /// filled tree, mirroring `newWindow(_:tree:...)`'s own undo setup --
    /// so a filled placeholder undoes/redoes exactly like a normal window
    /// from here on, and redo can never reopen it empty.
    func leoRegisterFilledPlaceholderUndo() {
        leoMarkFilled()
        guard let undoManager else { return }
        let tree = surfaceTree
        let ghostty = self.ghostty
        undoManager.setActionName("New Window")
        undoManager.registerUndo(withTarget: self, expiresAfter: undoExpiration) { target in
            undoManager.disableUndoRegistration { target.closeWindow(nil) }
            undoManager.registerUndo(withTarget: ghostty, expiresAfter: target.undoExpiration) { ghostty in
                _ = TerminalController.newWindow(ghostty, tree: tree)
            }
        }
    }

    /// The first content of a window created empty (a Leo start screen):
    /// `windowDidLoad` ran with no surface, so no configured size
    /// (`window-width`/`window-height`, `window-maximize`) was applied.
    ///
    /// B-086: a window already shown keeps its frame (P1, P2) -- see
    /// `LeoInitialSizeDecision`. One not yet shown (filled on the turn it
    /// was made) takes the configured size, computed as `windowDidLoad`
    /// does: never read from the SwiftUI view, which hasn't caught up with
    /// the new surface yet and reports a far smaller size.
    /// `visibleFrame` is the screen area the window must fit; it defaults to
    /// the window's screen, and a test injects a fixed one.
    func leoApplyInitialSize(visibleFrame: NSRect? = nil) {
        // B-097: what `windowDidLoad` gives the container, so Reset Window
        // Size (and its menu item's enabled state) reads the configured
        // size, not the SwiftUI view's -- whether or not the window is
        // sized here.
        (window?.contentView as? TerminalViewContainer)?.initialContentSize = leoConfiguredContentSize

        guard let window, let defaultSize, LeoInitialSizeDecision.shouldSize(
            isVisible: window.isVisible, isAwaitingPresentation: pendingInitialPresentation != nil
        ) else { return }

        // `.frame` (maximize) doesn't depend on the content, so it applies
        // exactly as `windowDidLoad` does.
        guard case .contentIntrinsicSize = defaultSize else {
            defaultSize.apply(to: window)
            return
        }

        guard let asked = leoConfiguredContentSize else { return }
        let screen = window.screen ?? NSScreen.main
        let area = visibleFrame ?? screen?.visibleFrame
        let content = window.contentRect(forFrameRect: window.frame).size
        let chrome = CGSize(width: window.frame.width - content.width, height: window.frame.height - content.height)
        window.setContentSize(area.map { LeoInitialSizeDecision.fittedContentSize(asked, chrome: chrome, visibleFrame: $0) } ?? asked)
        window.constrainToScreen(visibleFrame: area)
        if visibleFrame == nil, let screen {
            let frame = adjustForWindowPosition(frame: window.frame, on: screen)
            window.setFrameOrigin(frame.origin)
        }
    }

    /// The window content size `window-width`/`window-height` ask for: the
    /// focused surface's, plus the sidebar when it shows. Nil when unset.
    private var leoConfiguredContentSize: NSSize? {
        LeoInitialSizeDecision.contentSize(
            initialSize: focusedSurface?.initialSize,
            sidebarWidth: leoSession.flatMap { $0.isSidebarVisible ? $0.displayedWidth : nil },
            dividerWidth: LeoSidebarSplitMetrics.dividerWidth
        )
    }

    override var windowNibName: NSNib.Name? {
        let defaultValue = "Terminal"

        // MARK: Leo -- this controller's own app config rather than the app
        // delegate's (B-074): the same object in the app, and it lets a
        // test build a window of any titlebar style through this path.
        let config = ghostty.config

        // If we have no window decorations, there's no reason to do anything but
        // the default titlebar (because there will be no titlebar).
        if !config.windowDecorations {
            return defaultValue
        }

        // MARK: Leo -- an agent window ignores `macos-titlebar-style`: every
        // style but `native` conflicts with its unified toolbar.
        if leoRuntime != nil { return "TerminalLeoAgent" }

        let nib = switch config.macosTitlebarStyle {
        case .native: "Terminal"
        case .hidden: "TerminalHiddenTitlebar"
        case .transparent: "TerminalTransparentTitlebar"
        case .tabs:
#if compiler(>=6.2)
            if #available(macOS 26.0, *) {
                "TerminalTabsTitlebarTahoe"
            } else {
                "TerminalTabsTitlebarVentura"
            }
#else
            "TerminalTabsTitlebarVentura"
#endif
        }

        return nib
    }

    /// This is set to true when we care about frame changes. This is a small optimization since
    /// this controller registers a listener for ALL frame change notifications and this lets us bail
    /// early if we don't care.
    private var tabListenForFrame: Bool = false

    /// This is the hash value of the last tabGroup.windows array. We use this to detect order
    /// changes in the list.
    private var tabWindowsHash: Int = 0

    /// The initial window presentation is deferred by one runloop turn in a few places so
    /// AppKit can settle tab/window state first. Close actions must cancel it to avoid
    /// re-showing a tab/window that was already closed.
    private var pendingInitialPresentation: DispatchWorkItem?

    /// This is set to false by init if the window managed by this controller should not be restorable.
    /// For example, terminals executing custom scripts are not restorable.
    private var restorable: Bool = true

    /// The configuration derived from the Ghostty config so we don't need to rely on references.
    private(set) var derivedConfig: DerivedConfig

    /// The notification cancellable for focused surface property changes.
    private var surfaceAppearanceCancellables: Set<AnyCancellable> = []

    init(_ ghostty: Ghostty.App,
         withBaseConfig base: Ghostty.SurfaceConfiguration? = nil,
         withSurfaceTree tree: SplitTree<Ghostty.SurfaceView>? = nil,
         parent: NSWindow? = nil,
         // MARK: Leo
         leoIsPlaceholder: Bool = false
    ) {
        // The window we manage is not restorable if we've specified a command
        // to execute. We do this because the restored window is meaningless at the
        // time of writing this: it'd just restore to a shell in the same directory
        // as the script. We may want to revisit this behavior when we have scrollback
        // restoration.
        self.restorable = (base?.command ?? "") == ""

        // Setup our initial derived config based on the current app config
        self.derivedConfig = DerivedConfig(ghostty.config)

        // MARK: Leo
        // Must be set before `super.init(...)` below: that call's `self.
        // surfaceTree = tree` assignment synchronously fires `didSet` ->
        // `surfaceTreeDidChange`, which is what this flag guards against
        // auto-closing a deliberately-empty placeholder window. Setting it
        // any later (e.g. on the object `leoNewPlaceholderWindow` returns)
        // would be too late -- that very first `surfaceTreeDidChange` call
        // already happened by then.
        self.leoIsUnfilledPlaceholder = leoIsPlaceholder
        self.leoHasShownContent = !leoIsPlaceholder

        super.init(ghostty, baseConfig: base, surfaceTree: tree)

        // Setup our notifications for behaviors
        let center = NotificationCenter.default
        center.addObserver(
            self,
            selector: #selector(onToggleFullscreen),
            name: Ghostty.Notification.ghosttyToggleFullscreen,
            object: nil)
        center.addObserver(
            self,
            selector: #selector(onMoveTab),
            name: .ghosttyMoveTab,
            object: nil)
        center.addObserver(
            self,
            selector: #selector(onGotoTab),
            name: Ghostty.Notification.ghosttyGotoTab,
            object: nil)
        center.addObserver(
            self,
            selector: #selector(onCloseTab),
            name: .ghosttyCloseTab,
            object: nil)
        center.addObserver(
            self,
            selector: #selector(onCloseOtherTabs),
            name: .ghosttyCloseOtherTabs,
            object: nil)
        center.addObserver(
            self,
            selector: #selector(onCloseTabsOnTheRight),
            name: .ghosttyCloseTabsOnTheRight,
            object: nil)
        center.addObserver(
            self,
            selector: #selector(onResetWindowSize),
            name: .ghosttyResetWindowSize,
            object: nil
        )
        center.addObserver(
            self,
            selector: #selector(ghosttyConfigDidChange(_:)),
            name: .ghosttyConfigDidChange,
            object: nil
        )
        center.addObserver(
            self,
            selector: #selector(onFrameDidChange),
            name: NSView.frameDidChangeNotification,
            object: nil)
        center.addObserver(
            self,
            selector: #selector(onCloseWindow),
            name: .ghosttyCloseWindow,
            object: nil
        )
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported for this view")
    }

    deinit {
        // Remove all of our notificationcenter subscriptions
        let center = NotificationCenter.default
        center.removeObserver(self)
    }

    private func cancelPendingInitialPresentation() {
        pendingInitialPresentation?.cancel()
        pendingInitialPresentation = nil
    }

    private func scheduleInitialPresentation(_ block: @escaping () -> Void) {
        cancelPendingInitialPresentation()

        var scheduledWorkItem: DispatchWorkItem?
        scheduledWorkItem = DispatchWorkItem { [weak self] in
            guard let self else { return }
            defer { self.pendingInitialPresentation = nil }
            guard pendingInitialPresentation?.isCancelled == false else { return }
            block()
            leoInitialPresentationRan = true
        }

        let workItem = scheduledWorkItem!
        pendingInitialPresentation = workItem
        DispatchQueue.main.async(execute: workItem)
    }

    // MARK: Base Controller Overrides

    override func surfaceTreeDidChange(from: SplitTree<Ghostty.SurfaceView>, to: SplitTree<Ghostty.SurfaceView>) {
        super.surfaceTreeDidChange(from: from, to: to)

        // Whenever our surface tree changes in any way (new split, close split, etc.)
        // we want to invalidate our state.
        invalidateRestorableState()

        // Update our zoom state
        if let window = window as? TerminalWindow {
            window.surfaceIsZoomed = to.zoomed != nil
        }

        // If our surface tree is now nil then we close our window.
        // MARK: Leo -- see `LeoPlaceholderCloseDecision`'s doc.
        if LeoPlaceholderCloseDecision.shouldCloseOnEmptyTree(
            isEmpty: to.isEmpty, isUnfilledPlaceholder: leoIsUnfilledPlaceholder, hasUnsavedEdits: leoHasUnsavedEdits) {
            self.window?.close()
        }
    }

    override func replaceSurfaceTree(
        _ newTree: SplitTree<Ghostty.SurfaceView>,
        moveFocusTo newView: Ghostty.SurfaceView? = nil,
        moveFocusFrom oldView: Ghostty.SurfaceView? = nil,
        undoAction: String? = nil
    ) {
        // We have a special case if our tree is empty to close our tab immediately.
        // This makes it so that undo is handled properly.
        if newTree.isEmpty {
            closeTabImmediately()
            return
        }

        super.replaceSurfaceTree(
            newTree,
            moveFocusTo: newView,
            moveFocusFrom: oldView,
            undoAction: undoAction)
    }

    // MARK: Terminal Creation

    /// Returns all the available terminal controllers present in the app currently.
    static var all: [TerminalController] {
        return NSApplication.shared.windows.compactMap {
            $0.windowController as? TerminalController
        }
    }

    // Keep track of the last point that our window was launched at so that new
    // windows "cascade" over each other and don't just launch directly on top
    // of each other.
    private static var lastCascadePoint = NSPoint(x: 0, y: 0)

    // MARK: Leo -- `LeoLaunchPlaceholderWindow` (B-085)

    /// The point the next window cascades from, for tests that open
    /// windows to put back afterwards (B-094).
    static var leoCascadePoint: NSPoint {
        get { lastCascadePoint }
        set { lastCascadePoint = newValue }
    }

    /// The window's initial presentation is still queued: it has neither
    /// run nor been cancelled by a close (B-094).
    var leoIsAwaitingPresentation: Bool { pendingInitialPresentation != nil }

    /// Held before this window closes: `newTab` cascades its window then,
    /// from this window's top left, landing on its spot.
    func holdSpotForReplacement() {
        guard let frame = window?.frame else { return }
        Self.lastCascadePoint = NSPoint(x: frame.minX, y: frame.maxY)
    }

    /// Held again after the close (`windowWillClose` moves the cascade
    /// point to the key window) for a `newWindow` window, which cascades a
    /// turn later. That cascade only reads it with other windows still
    /// open; alone, the window keeps the frame it restored, which is this
    /// window's too. Like any closed terminal window it is freed once AppKit
    /// lets go of it, even while Leo sits idle, if within
    /// `LeoEventLoop.closedWindowWakeLimit` (`wakeUntilFreed`, B-143). The
    /// New Tab replacing it holds it only weakly, for redo.
    func closeReplacedLeoPlaceholder() {
        guard let window else { return }
        let frame = window.frame
        window.close()
        Self.lastCascadePoint = NSPoint(x: frame.minX, y: frame.maxY)
    }

    private static func applyCascade(to window: NSWindow, hasFixedPos: Bool) {
        if hasFixedPos { return }

        if all.count > 1 {
            lastCascadePoint = window.cascadeTopLeft(from: lastCascadePoint)
        } else {
            // We assume the window frame is already correct at this point,
            // so we pass .zero to let cascade use the current frame position.
            lastCascadePoint = window.cascadeTopLeft(from: .zero)
        }
    }

    // The preferred parent terminal controller.
    static var preferredParent: TerminalController? {
        all.first {
            $0.window?.isMainWindow ?? false
        } ?? lastMain ?? all.last
    }

    // The last controller to be main. We use this when paired with "preferredParent"
    // to find the preferred window to attach new tabs, perform actions, etc. We
    // always prefer the main window but if there isn't any (because we're triggered
    // by something like an App Intent) then we prefer the most previous main.
    static private(set) weak var lastMain: TerminalController?

    /// The "new window" action.
    static func newWindow(
        _ ghostty: Ghostty.App,
        withBaseConfig baseConfig: Ghostty.SurfaceConfiguration? = nil,
        withParent explicitParent: NSWindow? = nil
    ) -> TerminalController {
        let c = TerminalController.init(ghostty, withBaseConfig: baseConfig)

        // Get our parent. Our parent is the one explicitly given to us,
        // otherwise the focused terminal, otherwise an arbitrary one.
        let parent: NSWindow? = explicitParent ?? preferredParent?.window
        if let parentController = parent?.windowController as? TerminalController {
            c.isBackgroundOpaque = parentController.isBackgroundOpaque
        }

        if let parent, parent.styleMask.contains(.fullScreen) {
            // If our previous window was fullscreen then we want our new window to
            // be fullscreen. This behavior actually doesn't match the native tabbing
            // behavior of macOS apps where new windows create tabs when in native
            // fullscreen but this is how we've always done it. This matches iTerm2
            // behavior.
            c.toggleFullscreen(mode: .native)
        } else if let fullscreenMode = ghostty.config.windowFullscreen {
            switch fullscreenMode {
            case .native:
                // Native has to be done immediately so that our stylemask contains
                // fullscreen for the logic later in this method.
                c.toggleFullscreen(mode: .native)

            case .nonNative, .nonNativeVisibleMenu, .nonNativePaddedNotch:
                // If we're non-native then we have to do it on a later loop
                // so that the content view is setup.
                DispatchQueue.main.async {
                    c.toggleFullscreen(mode: fullscreenMode)
                }
            }
        }

        c.scheduleInitialPresentation {
            // We're dispatching this async because in some cases AppKit will tab this window,
            // although we have a check in `windowDidLoad` and it works in most cases, but not for AppIntent
            //
            // That weird tabbing behavior only happens in the following cases at the point of writing.
            // - Creating a window via the Shortcuts app for now.
            // - Creating a window via `New Ghostty Window Here` service.
            c.showWindowSafely(self)

            // Only cascade if we aren't fullscreen.
            if let window = c.window {
                if !window.styleMask.contains(.fullScreen) {
                    let hasFixedPos = c.derivedConfig.windowPositionX != nil && c.derivedConfig.windowPositionY != nil
                    // We're dispatching this async because otherwise the lastCascadePoint doesn't
                    // take effect after positioning in `showWindow`. Our best theory is there is
                    // some next-event-loop-tick logic that Cocoa is doing that we need to be after.
                    DispatchQueue.main.async {
                        Self.applyCascade(to: window, hasFixedPos: hasFixedPos)
                    }
                }
            }

            // All new_window actions force our app to be active, so that the new
            // window is focused and visible.
            NSApp.activate(ignoringOtherApps: true)
        }

        // Setup our undo
        if let undoManager = c.undoManager {
            undoManager.setActionName("New Window")
            undoManager.registerUndo(
                withTarget: c,
                expiresAfter: c.undoExpiration
            ) { target in
                // Close the window when undoing
                undoManager.disableUndoRegistration {
                    target.closeWindow(nil)
                }

                // Register redo action
                undoManager.registerUndo(
                    withTarget: ghostty,
                    expiresAfter: target.undoExpiration
                ) { ghostty in
                    _ = TerminalController.newWindow(
                        ghostty,
                        withBaseConfig: baseConfig,
                        withParent: explicitParent)
                }
            }
        }

        // MARK: Leo -- an untouched launch window gives way to this one,
        // unless it asked for it (B-085).
        (NSApp.delegate as? AppDelegate)?.leoLaunchPlaceholder.windowDidOpen(c, parent: explicitParent?.windowController)

        return c
    }

    /// Create a new window with an existing split tree.
    /// The window will be sized to match the tree's current view bounds if available.
    /// - Parameters:
    ///   - ghostty: The Ghostty app instance.
    ///   - tree: The split tree to use for the new window.
    ///   - position: Optional screen position (top-left corner) for the new window.
    ///               If nil, the window will cascade from the last cascade point.
    static func newWindow(
        _ ghostty: Ghostty.App,
        tree: SplitTree<Ghostty.SurfaceView>,
        position: NSPoint? = nil,
        confirmUndo: Bool = true,
        inheritBackgroundOpacity: Bool? = nil
    ) -> TerminalController {
        // Calculate the target frame based on the tree's view bounds
        // before moving into the new window
        let treeSize: CGSize? = tree.root?.viewBounds()

        let c = TerminalController.init(ghostty, withSurfaceTree: tree)
        if let inheritBackgroundOpacity {
            c.isBackgroundOpaque = inheritBackgroundOpacity
        }

        // Showing window in current event loop works so far with dragging surface into
        // a new window, but remember to defer the cascade when you move it inside
        // `scheduleInitialPresentation` to solve other issues in the future.
        c.showWindowSafely(self)
        c.scheduleInitialPresentation {
            if let window = c.window {
                // If we have a tree size, resize the window's content to match
                if let treeSize, treeSize.width > 0, treeSize.height > 0 {
                    window.setContentSize(treeSize)
                    window.constrainToScreen()
                }

                if !window.styleMask.contains(.fullScreen) {
                    if let position {
                        window.setFrameTopLeftPoint(position)
                        window.constrainToScreen()
                    } else {
                        let hasFixedPos = c.derivedConfig.windowPositionX != nil && c.derivedConfig.windowPositionY != nil
                        Self.applyCascade(to: window, hasFixedPos: hasFixedPos)
                    }
                }
            }
        }

        // Setup our undo
        if let undoManager = c.undoManager {
            undoManager.setActionName("New Window")
            undoManager.registerUndo(
                withTarget: c,
                expiresAfter: c.undoExpiration
            ) { target in
                undoManager.disableUndoRegistration {
                    if confirmUndo {
                        target.closeWindow(nil)
                    } else {
                        target.closeWindowImmediately()
                    }
                }

                undoManager.registerUndo(
                    withTarget: ghostty,
                    expiresAfter: target.undoExpiration
                ) { ghostty in
                    _ = TerminalController.newWindow(
                        ghostty,
                        tree: tree,
                        inheritBackgroundOpacity: inheritBackgroundOpacity
                    )
                }
            }
        }

        return c
    }

    static func newTab(
        _ ghostty: Ghostty.App,
        from parent: NSWindow? = nil,
        withBaseConfig baseConfig: Ghostty.SurfaceConfiguration? = nil
    ) -> TerminalController? {
        // Making sure that we're dealing with a TerminalController. If not,
        // then we just create a new window.
        guard let parent,
              let parentController = parent.windowController as? TerminalController else {
            return newWindow(ghostty, withBaseConfig: baseConfig, withParent: parent)
        }

        // If our parent is in non-native fullscreen, then new tabs do not work.
        // See: https://github.com/mitchellh/ghostty/issues/392
        if let fullscreenStyle = parentController.fullscreenStyle,
           fullscreenStyle.isFullscreen && !fullscreenStyle.supportsTabs {
            let alert = NSAlert()
            alert.messageText = "Cannot Create New Tab"
            alert.informativeText = "New tabs are unsupported while in non-native fullscreen. Exit fullscreen and try again."
            alert.addButton(withTitle: "OK")
            alert.alertStyle = .warning
            alert.beginSheetModal(for: parent)
            return nil
        }

        // Create a new window and add it to the parent
        let controller = TerminalController.init(ghostty, withBaseConfig: baseConfig)
        controller.isBackgroundOpaque = parentController.isBackgroundOpaque
        guard let window = controller.window else { return controller }

        // If the parent is miniaturized, then macOS exhibits really strange behaviors
        // so we have to bring it back out.
        if parent.isMiniaturized { parent.deminiaturize(self) }

        // If our parent tab group already has this window, macOS added it and
        // we need to remove it so we can set the correct order in the next line.
        // If we don't do this, macOS gets really confused and the tabbedWindows
        // state becomes incorrect.
        //
        // At the time of writing this code, the only known case this happens
        // is when the "+" button is clicked in the tab bar.
        if let tg = parent.tabGroup,
           tg.windows.firstIndex(of: window) != nil {
            tg.removeWindow(window)
        }

        // If we don't allow tabs then we create a new window instead.
        if window.tabbingMode != .disallowed {
            let tabCreated: Bool
            // Add the window to the tab group and show it.
            switch ghostty.config.windowNewTabPosition {
            case "end":
                // If we already have a tab group and we want the new tab to open at the end,
                // then we use the last window in the tab group as the parent.
                if let last = parent.tabGroup?.windows.last {
                    tabCreated = last.addTabbedWindowSafely(window, ordered: .above)
                } else {
                    fallthrough
                }

            case "current": fallthrough
            default:
                tabCreated = parent.addTabbedWindowSafely(window, ordered: .above)
            }
            if tabCreated {
                // We set the selectedWindow early here because we want the next window
                // to become first responder as quickly as possible. Usually this is
                // set while `-[NSWindowController showWindow:]` is called, but we're
                // dispatching it to resolve other issues.
                parent.tabGroup?.selectedWindow = window
            }
        }

        // showWindow makes regular windows key and ordered front. AppKit can
        // throw while selecting a tab if its fullscreen stack is inconsistent,
        // so this must cross the Objective-C exception bridge.
        // We don't need to dispatch this because `tabbingMode = .disallowed`
        // for HiddenTitlebarTerminalWindow.
        controller.showWindowSafely(self)

        // Windows with `macos-titlebar-style = hidden` create new windows when the
        // new tab binding is pressed, we should cascade those windows as well.

        // We're dispatching this async because otherwise the lastCascadePoint doesn't
        // take effect after position in `showWindow`. Our best theory is there is some
        // next-event-loop-tick logic that Cocoa is doing that we need to be after.
        controller.scheduleInitialPresentation {
            // Only cascade if we aren't fullscreen and are alone in the tab group.
            if !window.styleMask.contains(.fullScreen) &&
                window.tabGroup?.windows.count ?? 1 == 1 {
                let hasFixedPos = controller.derivedConfig.windowPositionX != nil && controller.derivedConfig.windowPositionY != nil
                Self.applyCascade(to: window, hasFixedPos: hasFixedPos)
            }

            // We also activate our app so that it becomes front. This may be
            // necessary for the dock menu.
            NSApp.activate(ignoringOtherApps: true)
        }

        // It takes an event loop cycle until the macOS tabGroup state becomes
        // consistent which causes our tab labeling to be off when the "+" button
        // is used in the tab bar. This fixes that. If we can find a more robust
        // solution we should do that.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) {
            controller.relabelTabs()
        }

        // Setup our undo
        if let undoManager = parentController.undoManager {
            undoManager.setActionName("New Tab")
            // MARK: Leo -- the parent is held weakly: an action that outlives
            // it (a launch window this tab replaced, B-143) must not keep the
            // closed window alive. Without it, redo opens a window instead.
            undoManager.registerUndo(
                withTarget: controller,
                expiresAfter: controller.undoExpiration
            ) { [weak parent] target in
                // Close the tab when undoing
                undoManager.disableUndoRegistration {
                    target.closeTab(nil)
                }

                // Register redo action
                undoManager.registerUndo(
                    withTarget: ghostty,
                    expiresAfter: target.undoExpiration
                ) { [weak parent] ghostty in
                    _ = TerminalController.newTab(
                        ghostty,
                        from: parent,
                        withBaseConfig: baseConfig)
                }
            }
        }

        // MARK: Leo -- with tabs off (D-098) this is a window of its own; an
        // untouched launch window gives way to it (B-085). Every caller names
        // a parent, the launch window when it's the preferred one, so unlike
        // `newWindow` the parent can't tell who asked.
        (NSApp.delegate as? AppDelegate)?.leoLaunchPlaceholder.windowDidOpen(controller)

        return controller
    }

    // MARK: - Methods

    @objc private func ghosttyConfigDidChange(_ notification: Notification) {
        // Get our managed configuration object out
        guard let config = notification.userInfo?[
            Notification.Name.GhosttyConfigChangeKey
        ] as? Ghostty.Config else { return }

        // If this is an app-level config update then we update some things.
        if notification.object == nil {
            // Update our derived config
            self.derivedConfig = DerivedConfig(config)

            // If we have no surfaces in our window (is that possible?) then we update
            // our window appearance based on the root config. If we have surfaces, we
            // don't call this because focused surface changes will trigger appearance updates.
            if surfaceTree.isEmpty {
                syncAppearance(.init(config))
            }

            return
        }
        /// Surface-level config will be updated in
        /// ``Ghostty/Ghostty/SurfaceView/derivedConfig`` then
        /// ``TerminalController/focusedSurfaceDidChange(to:)``
    }

    /// Update the accessory view of each tab according to the keyboard
    /// shortcut that activates it (if any). This is called when the key window
    /// changes, when a window is closed, and when tabs are reordered
    /// with the mouse.
    func relabelTabs() {
        // We only listen for frame changes if we have more than 1 window,
        // otherwise the accessory view doesn't matter.
        tabListenForFrame = window?.tabbedWindows?.count ?? 0 > 1

        if let windows = window?.tabbedWindows as? [TerminalWindow] {
            for (tab, window) in zip(1..., windows) {
                // We need to clear any windows beyond this because they have had
                // a keyEquivalent set previously.
                guard tab <= 9 else {
                    window.keyEquivalent = ""
                    continue
                }

                if let equiv = ghostty.config.keyboardShortcut(for: "goto_tab:\(tab)") {
                    window.keyEquivalent = "\(equiv)"
                } else {
                    window.keyEquivalent = ""
                }
            }
        }
    }

    private func fixTabBar() {
        // We do this to make sure that the tab bar will always re-composite. If we don't,
        // then the it will "drag" pieces of the background with it when a transparent
        // window is moved around.
        //
        // There might be a better way to make the tab bar "un-lazy", but I can't find it.
        if let window = window, !window.isOpaque {
            window.isOpaque = true
            window.isOpaque = false
        }
    }

    @objc private func onFrameDidChange(_ notification: NSNotification) {
        // This is a huge hack to set the proper shortcut for tab selection
        // on tab reordering using the mouse. There is no event, delegate, etc.
        // as far as I can tell for when a tab is manually reordered with the
        // mouse in a macOS-native tab group, so the way we detect it is setting
        // the accessoryView "postsFrameChangedNotification" to true, listening
        // for the view frame to change, comparing the windows list, and
        // relabeling the tabs.
        guard tabListenForFrame else { return }
        guard let v = self.window?.tabbedWindows?.hashValue else { return }
        guard tabWindowsHash != v else { return }
        tabWindowsHash = v
        self.relabelTabs()
    }

    override func syncAppearance() {
        // When our focus changes, we update our window appearance based on the
        // currently focused surface.
        guard let focusedSurface else { return }
        syncAppearance(focusedSurface.derivedConfig)
    }

    private func syncAppearance(_ surfaceConfig: Ghostty.SurfaceView.DerivedConfig) {
        // Let our window handle its own appearance
        guard let window = window as? TerminalWindow else { return }

        // Sync our zoom state for splits
        window.surfaceIsZoomed = surfaceTree.zoomed != nil

        // Set the font for the window and tab titles.
        if let titleFontName = surfaceConfig.windowTitleFontFamily {
            window.titlebarFont = NSFont(name: titleFontName, size: NSFont.systemFontSize)
        } else {
            window.titlebarFont = nil
        }

        // Call this last in case it uses any of the properties above.
        window.syncAppearance(surfaceConfig)
        terminalViewContainer?.ghosttyConfigDidChange(ghostty.config, preferredBackgroundColor: window.preferredBackgroundColor)
    }

    /// Adjusts the given frame for the configured window position.
    func adjustForWindowPosition(frame: NSRect, on screen: NSScreen) -> NSRect {
        guard let x = derivedConfig.windowPositionX else { return frame }
        guard let y = derivedConfig.windowPositionY else { return frame }

        // Convert top-left coordinates to bottom-left origin using our utility extension
        let origin = screen.origin(
            fromTopLeftOffsetX: CGFloat(x),
            offsetY: CGFloat(y),
            windowSize: frame.size)

        // Clamp the origin to ensure the window stays fully visible on screen
        var safeOrigin = origin
        let vf = screen.visibleFrame
        safeOrigin.x = min(max(safeOrigin.x, vf.minX), vf.maxX - frame.width)
        safeOrigin.y = min(max(safeOrigin.y, vf.minY), vf.maxY - frame.height)

        // Return our new origin
        var result = frame
        result.origin = safeOrigin
        return result
    }

    /// This is called anytime a node in the surface tree is being removed.
    override func closeSurface(
        _ node: SplitTree<Ghostty.SurfaceView>.Node,
        withConfirmation: Bool = true
    ) {
        // MARK: Leo -- a terminal row's shell closing asks about its row's
        // unsaved editor edits first, split or not (B-274).
        if withConfirmation, leoDeferCloseOfRows(in: node, retry: { [weak self] in
            guard let self, surfaceTree.contains(node) else { return }
            closeSurface(node, withConfirmation: true)
        }) { return }

        // If this isn't the root then we're dealing with a split closure.
        if surfaceTree.root != node {
            // MARK: Leo -- the confirm names the pane it closes (B-088).
            guard withConfirmation else {
                super.closeSurface(node, withConfirmation: false)
                return
            }
            guard surfaceTree.contains(node) else { return }
            leoConfirmClosingPane(node) { [weak self] in self?.leoCloseConfirmedPane(node) }
            return
        }

        // MARK: Leo -- a terminal row closes, not its window (B-057).
        if leoCloseTerminalRow(node, withConfirmation: withConfirmation) { return }

        // More than 1 window means we have tabs and we're closing a tab
        if window?.tabGroup?.windows.count ?? 0 > 1 {
            if withConfirmation {
                closeTab(nil)
            } else {
                closeTabImmediately()
            }
            return
        }

        // 1 window, closing the window
        if withConfirmation {
            closeWindow(nil)
        } else {
            closeWindowImmediately()
        }
    }

    /// A split's pane whose confirm was answered Close (B-088): upstream's
    /// own close, which skips a pane that's no longer in the tree.
    private func leoCloseConfirmedPane(_ node: SplitTree<Ghostty.SurfaceView>.Node) {
        super.closeSurface(node, withConfirmation: false)
    }

    func closeTabImmediately(registerRedo: Bool = true) {
        guard let window = window else { return }
        // Leo: a tab with unsaved editor edits stays (it can't ask here).
        if leoKeepForUnsavedEdits() { return }
        guard let tabGroup = window.tabGroup,
                tabGroup.windows.count > 1 else {
            closeWindowImmediately()
            return
        }

        cancelPendingInitialPresentation()

        // Undo
        if let undoManager, let undoState {
            // Register undo action to restore the tab
            undoManager.setActionName("Close Tab")
            undoManager.registerUndo(
                withTarget: ghostty,
                expiresAfter: undoExpiration
            ) { ghostty in
                let newController = TerminalController(ghostty, with: undoState)

                if registerRedo {
                    undoManager.registerUndo(
                        withTarget: newController,
                        expiresAfter: newController.undoExpiration
                    ) { target in
                        target.closeTabImmediately()
                    }
                }
            }
        }

        window.close()
    }

    private func closeOtherTabsImmediately() {
        guard let window = window else { return }
        guard let tabGroup = window.tabGroup else { return }
        guard tabGroup.windows.count > 1 else { return }

        // Start an undo grouping
        if let undoManager {
            undoManager.beginUndoGrouping()
        }
        defer {
            undoManager?.endUndoGrouping()
        }

        // Iterate through all tabs except the current one.
        for window in tabGroup.windows where window != self.window {
            // We ignore any non-terminal tabs. They don't currently exist and we can't
            // properly undo them anyways so I'd rather ignore them and get a bug report
            // later if and when we introduce non-terminal tabs.
            if let controller = window.windowController as? TerminalController {
                // We must not register a redo, because it messes with our own redo
                // that we register later.
                controller.closeTabImmediately(registerRedo: false)
            }
        }

        if let undoManager {
            undoManager.setActionName("Close Other Tabs")

            // We need to register an undo that refocuses this window. Otherwise, the
            // undo operation above for each tab will steal focus.
            undoManager.registerUndo(
                withTarget: self,
                expiresAfter: undoExpiration
            ) { target in
                DispatchQueue.main.async {
                    target.window?.makeKeyAndOrderFront(nil)
                }

                // Register redo action
                undoManager.registerUndo(
                    withTarget: target,
                    expiresAfter: target.undoExpiration
                ) { target in
                    target.closeOtherTabsImmediately()
                }
            }
        }
    }

    private func closeTabsOnTheRightImmediately() {
        guard let window = window else { return }
        guard let tabGroup = window.tabGroup else { return }
        guard let currentIndex = tabGroup.windows.firstIndex(of: window) else { return }

        let tabsToClose = tabGroup.windows.enumerated().filter { $0.offset > currentIndex }
        guard !tabsToClose.isEmpty else { return }

        undoManager?.beginUndoGrouping()
        defer {
            undoManager?.endUndoGrouping()
        }

        for (_, candidate) in tabsToClose {
            if let controller = candidate.windowController as? TerminalController {
                controller.closeTabImmediately(registerRedo: false)
            }
        }

        if let undoManager {
            undoManager.setActionName("Close Tabs to the Right")

            undoManager.registerUndo(
                withTarget: self,
                expiresAfter: undoExpiration
            ) { target in
                DispatchQueue.main.async {
                    target.window?.makeKeyAndOrderFront(nil)
                }

                undoManager.registerUndo(
                    withTarget: target,
                    expiresAfter: target.undoExpiration
                ) { target in
                    target.closeTabsOnTheRightImmediately()
                }
            }
        }
    }

    /// Closes the current window (including any other tabs) immediately and without
    /// confirmation. This will setup proper undo state so the action can be undone.
    func closeWindowImmediately() {
        guard let window = window else { return }
        // Leo: tabs with unsaved editor edits stay; the others close.
        if leoCloseWindowKeepingUnsavedEdits() { return }

        cancelPendingInitialPresentation()

        registerUndoForCloseWindow()

        if let tabGroup = window.tabGroup, tabGroup.windows.count > 1 {
            tabGroup.windows.forEach { window in
                // Clear out the surfacetree to ensure there is no undo state.
                // This prevents unnecessary undos registered since AppKit may
                // process them on later ticks so we can't just disable undo registration.
                if let controller = window.windowController as? TerminalController {
                    controller.cancelPendingInitialPresentation()
                    controller.surfaceTree = .init()
                }

                window.close()
            }
        } else {
            window.close()
        }
    }

    /// Registers undo for closing window(s), handling both single windows and tab groups.
    private func registerUndoForCloseWindow() {
        guard let undoManager, undoManager.isUndoRegistrationEnabled else { return }
        guard let window else { return }

        // If we don't have a tab group or we don't have multiple tabs, then
        // do a normal single window close.
        guard let tabGroup = window.tabGroup,
              tabGroup.windows.count > 1 else {
            // No tabs, just save this window's state
            if let undoState {
                // Register undo action to restore the window
                undoManager.setActionName("Close Window")
                undoManager.registerUndo(
                    withTarget: ghostty,
                    expiresAfter: undoExpiration) { ghostty in
                        // Restore the undo state
                        let newController = TerminalController(ghostty, with: undoState)

                        // Register redo action
                        undoManager.registerUndo(
                            withTarget: newController,
                            expiresAfter: newController.undoExpiration) { target in
                                target.closeWindowImmediately()
                            }
                    }
            }

            return
        }

        // Multiple windows in tab group - collect all undo states in sorted order
        // by tab ordering. Also track which window was key.
        let undoStates = tabGroup.windows
            .compactMap { tabWindow -> UndoState? in
                guard let controller = tabWindow.windowController as? TerminalController,
                      var undoState = controller.undoState else { return nil }
                // Clear the tab group reference since it is unneeded. It should be
                // garbage collected but we want to be extra sure we don't try to
                // restore into it because we're going to recreate it.
                undoState.tabGroup = nil
                return undoState
            }
            .sorted { (lhs, rhs) in
                switch (lhs.tabIndex, rhs.tabIndex) {
                case let (l?, r?): return l < r
                case (_?, nil): return true
                case (nil, _?): return false
                case (nil, nil): return true
                }
            }

        // Find the index of the key window in our sorted states. This is a bit verbose
        // but we only need this for this style of undo so we don't want to add it to
        // UndoState.
        let keyWindowIndex: Int?
        if let keyWindow = tabGroup.windows.first(where: { $0.isKeyWindow }),
            let keyController = keyWindow.windowController as? TerminalController,
            let keyUndoState = keyController.undoState {
            keyWindowIndex = undoStates.firstIndex {
                $0.tabIndex == keyUndoState.tabIndex }
        } else {
            keyWindowIndex = nil
        }

        // Register undo action to restore all windows
        guard !undoStates.isEmpty else { return }

        undoManager.setActionName("Close Window")
        undoManager.registerUndo(
            withTarget: ghostty,
            expiresAfter: undoExpiration
        ) { ghostty in
            // Restore all windows in the tab group
            let controllers = undoStates.map { undoState in
                TerminalController(ghostty, with: undoState)
            }

            // The first controller becomes the parent window for all tabs.
            // If we don't have a first controller (shouldn't be possible?)
            // then we can't restore tabs.
            guard let firstController = controllers.first else { return }

            // Add all subsequent controllers as tabs to the first window
            for controller in controllers.dropFirst() {
                controller.showWindow(nil)
                if let firstWindow = firstController.window,
                   let newWindow = controller.window {
                    firstWindow.addTabbedWindowSafely(newWindow, ordered: .above)
                }
            }

            // Make the appropriate window key. If we had a key window, restore it.
            // Otherwise, make the last window key.
            if let keyWindowIndex, keyWindowIndex < controllers.count {
                controllers[keyWindowIndex].window?.makeKeyAndOrderFront(nil)
            } else {
                controllers.last?.window?.makeKeyAndOrderFront(nil)
            }

            // Register redo action on the first controller
            undoManager.registerUndo(
                withTarget: firstController,
                expiresAfter: firstController.undoExpiration
            ) { target in
                target.closeWindowImmediately()
            }
        }
    }

    /// Close all windows, asking for confirmation if necessary.
    static func closeAllWindows() {
        // Leo: unsaved editor edits are asked about first.
        if leoDeferClose(of: all.compactMap(\.window), retry: { closeAllWindows() }) { return }
        // The window we use for confirmations. Try to find the first window that
        // needs quit confirmation. This lets us attach the confirmation to something
        // that is running.
        // MARK: Leo -- hidden terminal rows' shells count (B-057).
        guard let confirmWindow = all.first(where: \.leoNeedsConfirmClose)?.window else {
            closeAllWindowsImmediately()
            return
        }

        let alert = NSAlert()
        alert.messageText = "Close All Windows?"
        alert.informativeText = "All terminal sessions will be terminated."
        alert.addButton(withTitle: "Close All Windows")
        alert.addButton(withTitle: "Cancel")
        alert.alertStyle = .warning
        alert.beginSheetModal(for: confirmWindow, completionHandler: { response in
            if response == .alertFirstButtonReturn {
                // This is important so that we avoid losing focus when Stage
                // Manager is used (#8336)
                alert.window.orderOut(nil)
                closeAllWindowsImmediately()
            }
        })
    }

    static private func closeAllWindowsImmediately() {
        let undoManager = (NSApp.delegate as? AppDelegate)?.undoManager
        undoManager?.beginUndoGrouping()
        all.forEach { $0.closeWindowImmediately() }
        undoManager?.setActionName("Close All Windows")
        undoManager?.endUndoGrouping()
    }

    // MARK: Undo/Redo

    /// The state that we require to recreate a TerminalController from an undo.
    struct UndoState {
        let frame: NSRect
        let surfaceTree: SplitTree<Ghostty.SurfaceView>
        let focusedSurface: UUID?
        let tabIndex: Int?
        weak var tabGroup: NSWindowTabGroup?
        let tabColor: TerminalTabColor
    }

    convenience init(_ ghostty: Ghostty.App, with undoState: UndoState) {
        self.init(ghostty, withSurfaceTree: undoState.surfaceTree)

        // Show the window and restore its frame
        showWindow(nil)
        if let window {
            window.setFrame(undoState.frame, display: true)
            if let terminalWindow = window as? TerminalWindow {
                terminalWindow.tabColor = undoState.tabColor
            }

            // If we have a tab group and index, restore the tab to its original position
            if let tabGroup = undoState.tabGroup,
               let tabIndex = undoState.tabIndex {
                if tabIndex < tabGroup.windows.count {
                    // Find the window that is currently at that index
                    let currentWindow = tabGroup.windows[tabIndex]
                    currentWindow.addTabbedWindowSafely(window, ordered: .below)
                } else {
                    tabGroup.windows.last?.addTabbedWindowSafely(window, ordered: .above)
                }

                // Make it the key window
                window.makeKeyAndOrderFront(nil)
            }

            // Restore focus to the previously focused surface
            if let focusedUUID = undoState.focusedSurface,
               let focusTarget = surfaceTree.first(where: { $0.id == focusedUUID }) {
                DispatchQueue.main.async {
                    Ghostty.moveFocus(to: focusTarget, from: nil)
                }
            } else if let focusedSurface = surfaceTree.first {
                // No prior focused surface or we can't find it, let's focus
                // the first.
                self.focusedSurface = focusedSurface
                DispatchQueue.main.async {
                    Ghostty.moveFocus(to: focusedSurface, from: nil)
                }
            }
        }
    }

    /// The current undo state for this controller
    var undoState: UndoState? {
        guard let window else { return nil }
        guard !surfaceTree.isEmpty else { return nil }
        return .init(
            frame: window.frame,
            surfaceTree: surfaceTree,
            focusedSurface: focusedSurface?.id,
            tabIndex: window.tabGroup?.windows.firstIndex(of: window),
            tabGroup: window.tabGroup,
            tabColor: (window as? TerminalWindow)?.tabColor ?? .none)
    }

    // MARK: - NSWindowController

    override func windowWillLoad() {
        // We do NOT want to cascade because we handle this manually from the manager.
        shouldCascadeWindows = false
    }

    override func windowDidLoad() {
        super.windowDidLoad()
        guard let window else { return }
        // MARK: Leo -- before any surface retitles it (B-070). From this
        // controller's own app config, which `TerminalWindow` titled the
        // window from (the same object in the app; B-081 lets a test load
        // one with a `title`), else the title the window loaded with.
        leoStartTitle = ghostty.config.title ?? window.title

        // I copy this because we may change the source in the future but also because
        // I regularly audit our codebase for "ghostty.config" access because generally
        // you shouldn't use it. Its safe in this case because for a new window we should
        // use whatever the latest app-level config is.
        let config = ghostty.config

        // Setting all three of these is required for restoration to work.
        window.isRestorable = restorable
        if restorable {
            window.restorationClass = TerminalWindowRestoration.self
            window.identifier = .init(String(describing: TerminalWindowRestoration.self))
        }

        // If we have only a single surface (no splits) and there is a default size then
        // we should resize to that default size.
        if case let .leaf(view) = surfaceTree.root {
            // If this is our first surface then our focused surface will be nil
            // so we force the focused surface to the leaf.
            focusedSurface = view
        }

        // Initialize our content view to the SwiftUI root
        // MARK: Leo
        // A Leo window never saves upstream's whole-window state: AppKit
        // restores it only through `LeoTerminalWindowRestoration`, which
        // brings back its Terminals rows (B-332), and only while it lists
        // one (`leoTerminalsDidChange`) -- else launch shows the start
        // screen. Never in a test host, whose windows are the debug app's.
        // Must run after the upstream restoration setup above, which
        // unconditionally sets `window.isRestorable`.
        window.isRestorable = false
        if LeoTerminalWindowRestoration.isEnabled {
            window.restorationClass = LeoTerminalWindowRestoration.self
            window.identifier = LeoTerminalWindowRestoration.identifier
        }
        let leoSession = (NSApp.delegate as? AppDelegate)?.leoRuntime.makeWindowSession(for: self)
        self.leoSession = leoSession
        let container = TerminalViewContainer {
            TerminalView(
                ghostty: ghostty, viewModel: self, delegate: self, leoSession: leoSession,
                leoSplitIgnoredEdges: LeoTitlebarInsets.splitIgnoredEdges(in: window))
        }

        // Set the initial content size on the container so that
        // intrinsicContentSize returns the correct value immediately,
        // without waiting for @FocusedValue to propagate through the
        // SwiftUI focus chain.
        // MARK: Leo
        container.initialContentSize = leoConfiguredContentSize

        window.contentView = container
        // MARK: Leo
        leoInstallAgentToolbar()
        // MARK: Leo -- not the sidebar's search field (B-075).
        leoLeaveInitialFocusToContent(container)

        // If we have a default size, we want to apply it.
        if let defaultSize {
            defaultSize.apply(to: window)

            if case .contentIntrinsicSize = defaultSize {
                if let screen = window.screen ?? NSScreen.main {
                    let frame = self.adjustForWindowPosition(frame: window.frame, on: screen)
                    window.setFrameOrigin(frame.origin)
                }
            }
        }

        // In various situations, macOS automatically tabs new windows. Ghostty handles
        // its own tabbing so we DONT want this behavior. This detects this scenario and undoes
        // it.
        //
        // Example scenarios where this happens:
        //   - When the system user tabbing preference is "always"
        //   - When the "+" button in the tab bar is clicked
        //
        // We don't run this logic in fullscreen because in fullscreen this will end up
        // removing the window and putting it into its own dedicated fullscreen, which is not
        // the expected or desired behavior of anyone I've found.
        //
        // We also only run this when the system tabbing preference is "always",
        // which is the only scenario AppKit will have auto-tabbed a fresh window
        // at this point: the tab bar "+" button goes through newWindowForTab
        // which we route through our own tab logic. This check matters because
        // accessing `window.tabGroup` materializes the window's tab group
        // machinery, which takes ~15-20ms and is otherwise not needed during
        // window creation.
        if NSWindow.userTabbingPreference == .always,
           !window.styleMask.contains(.fullScreen) {
            // If we have more than 1 window in our tab group we know we're a new window.
            // Since Ghostty manages tabbing manually this will never be more than one
            // at this point in the AppKit lifecycle (we add to the group after this).
            if let tabGroup = window.tabGroup, tabGroup.windows.count > 1 {
                window.tabGroup?.removeWindow(window)
            }
        }

        // Apply any additional appearance-related properties to the new window. We
        // apply this based on the root config but change it later based on surface
        // config (see focused surface change callback).
        syncAppearance(.init(config))
    }

    /// Setup correct window frame before showing the window
    override func showWindow(_ sender: Any?) {
        guard let terminalWindow = window as? TerminalWindow else { return }

        // Set the initial window position. This must happen after the window
        // is fully set up (content view, toolbar, default size) so that
        // decorations added by subclass awakeFromNib (e.g. toolbar for tabs
        // style) don't change the frame after the position is restored.
        let originChanged = terminalWindow.setInitialWindowPosition(
            x: derivedConfig.windowPositionX,
            y: derivedConfig.windowPositionY,
        )
        let restored = LastWindowPosition.shared.restore(
            terminalWindow,
            origin: !originChanged,
            size: defaultSize == nil,
        )

        // If nothing is changed for the frame,
        // we should center the window
        if !originChanged, !restored {
            // This doesn't work in `windowDidLoad` somehow
            terminalWindow.center()
        }

        super.showWindow(sender)

        syncAppearance()
    }

    // Shows the "+" button in the tab bar, responds to that click.
    override func newWindowForTab(_ sender: Any?) {
        // MARK: Leo
        if let leoSession, surfaceTree.isEmpty {
            (NSApp.delegate as? AppDelegate)?.leoRuntime.routeNewSurface(.placeholder, origin: leoSession.id)
            return
        }
        // Trigger the ghostty core event logic for a new tab.
        guard let surface = self.focusedSurface?.surface else { return }
        ghostty.newTab(surface: surface)
    }

    // MARK: NSWindowDelegate

    // TabGroupCloseCoordinator.Controller
    lazy private(set) var tabGroupCloseCoordinator = TabGroupCloseCoordinator()

    override func windowShouldClose(_ sender: NSWindow) -> Bool {
        tabGroupCloseCoordinator.windowShouldClose(sender) { [weak self] scope in
            guard let self else { return }
            switch scope {
            case .tab: closeTab(nil)
            case .window:
                guard self.window?.isFirstWindowInTabGroup ?? false else { return }
                closeWindow(nil)
            }
        }

        // We will always explicitly close the window using the above
        return false
    }

    // MARK: Leo -- quitting asks about a busy shell kept hidden for a
    // terminal row, as closing the window does (B-057).
    override func windowCanBeClosedWithoutConfirmation() -> Bool {
        super.windowCanBeClosedWithoutConfirmation() && leoSession?.terminals.hasBusyHiddenShell() != true
            && leoSession?.hasBusyDrawerShell != true
    }

    override func windowWillClose(_ notification: Notification) {
        super.windowWillClose(notification)
        leoWindowDidClose = true
        cancelPendingInitialPresentation()
        self.relabelTabs()

        // If we remove a window, we reset the cascade point to the key window so that
        // the next window cascade's from that one.
        if let focusedWindow = NSApplication.shared.keyWindow {
            // If we are NOT the focused window, then we are a tabbed window. If we
            // are closing a tabbed window, we want to set the cascade point to be
            // the next cascade point from this window.
            if focusedWindow != window {
                // The cascadeTopLeft call below should NOT move the window. Starting with
                // macOS 15, we found that specifically when used with the new window snapping
                // features of macOS 15, this WOULD move the frame. So we keep track of the
                // old frame and restore it if necessary. Issue:
                // https://github.com/ghostty-org/ghostty/issues/2565
                let oldFrame = focusedWindow.frame

                Self.lastCascadePoint = focusedWindow.cascadeTopLeft(from: .zero)

                if focusedWindow.frame != oldFrame {
                    focusedWindow.setFrame(oldFrame, display: true)
                }

                return
            }

            // If we are the focused window, then we set the last cascade point to
            // our own frame so that it shows up in the same spot.
            let frame = focusedWindow.frame
            Self.lastCascadePoint = NSPoint(x: frame.minX, y: frame.maxY)
        }
    }

    override func windowDidBecomeKey(_ notification: Notification) {
        super.windowDidBecomeKey(notification)
        self.relabelTabs()
        self.fixTabBar()
        // MARK: Leo (B-075)
        leoRebuildKeyViewLoop()
    }

    override func windowDidMove(_ notification: Notification) {
        super.windowDidMove(notification)
        self.fixTabBar()

        // Whenever we move save our last position for the next start.
        LastWindowPosition.shared.save(window)
    }

    override func windowDidResize(_ notification: Notification) {
        super.windowDidResize(notification)

        // Whenever we resize save our last position and size for the next start.
        LastWindowPosition.shared.save(window)

        if let window = self.window as? TerminalWindow {
            // Expand the title frame to new width.
            // This is needed because when the new window size becomes bigger,
            // window's title will be clipped again.
            window.syncWindowTitleAppearance()
        }
    }

    func windowDidBecomeMain(_ notification: Notification) {
        // Whenever we get focused, use that as our last window position for
        // restart. This differs from Terminal.app but matches iTerm2 behavior
        // and I think its sensible.
        LastWindowPosition.shared.save(window)

        // Remember our last main
        Self.lastMain = self
    }

    // Called when the window will be encoded. We handle the data encoding here in the
    // window controller.
    func window(_ window: NSWindow, willEncodeRestorableState state: NSCoder) {
        // MARK: Leo -- a Leo window saves its Terminals rows alone (B-332).
        if let leoSession {
            leoSession.savedTerminals()?.encode(with: state)
            return
        }
        let data = TerminalRestorableState(from: self)
        data.encode(with: state)
    }

    // MARK: First Responder

    @IBAction func newWindow(_ sender: Any?) {
        // MARK: Leo
        // The start screen asks for a window of its own: the bare start
        // screen, not the palette (B-145).
        if leoSession != nil, surfaceTree.isEmpty {
            (NSApp.delegate as? AppDelegate)?.leoOpenStartScreenWindow()
            return
        }
        guard let surface = focusedSurface?.surface else { return }
        ghostty.newWindow(surface: surface)
    }

    @IBAction func newTab(_ sender: Any?) {
        // MARK: Leo -- ⌘T on the start screen is a new terminal row too (B-057).
        if let leoSession, surfaceTree.isEmpty {
            (NSApp.delegate as? AppDelegate)?.leoRuntime.newTerminal(origin: leoSession.id)
            return
        }
        guard let surface = focusedSurface?.surface else { return }
        ghostty.newTab(surface: surface)
    }

    // Leo: ⌘W in the terminal asks about unsaved editor edits first when
    // it would close the tab.
    @IBAction override func close(_ sender: Any) {
        if leoDeferCloseOfLastSplit(retry: { super.close(sender) }) { return }
        super.close(sender)
    }

    @IBAction func closeTab(_ sender: Any?) {
        guard let window = window else { return }
        if Self.leoDeferClose(of: [window], retry: { [weak self] in self?.closeTab(sender) }) { return }
        guard window.tabGroup?.windows.count ?? 0 > 1 else {
            closeWindow(sender)
            return
        }

        // MARK: Leo -- hidden terminal rows' shells count (B-057).
        guard Self.leoAnyNeedsConfirmClose([window]) else {
            closeTabImmediately()
            return
        }

        confirmClose(
            messageText: "Close Tab?",
            informativeText: "The terminal still has a running process. If you close the tab the process will be killed."
        ) {
            self.closeTabImmediately()
        }
    }

    @IBAction func closeOtherTabs(_ sender: Any?) {
        guard let window = window else { return }
        guard let tabGroup = window.tabGroup else { return }

        // If we only have one window then we have no other tabs to close
        guard tabGroup.windows.count > 1 else { return }
        // Leo: unsaved editor edits in the other tabs are asked about first.
        if Self.leoDeferClose(of: tabGroup.windows.filter { $0 != window }, retry: { [weak self] in self?.closeOtherTabs(sender) }) { return }

        // Check if we have to confirm close.
        // MARK: Leo -- hidden terminal rows' shells count (B-057).
        guard Self.leoAnyNeedsConfirmClose(tabGroup.windows.filter { $0 != window }) else {
            self.closeOtherTabsImmediately()
            return
        }

        confirmClose(
            messageText: "Close Other Tabs?",
            informativeText: "At least one other tab still has a running process. If you close the tab the process will be killed."
        ) {
            self.closeOtherTabsImmediately()
        }
    }

    @IBAction func closeTabsOnTheRight(_ sender: Any?) {
        guard let window = window else { return }
        guard let tabGroup = window.tabGroup else { return }
        guard let currentIndex = tabGroup.windows.firstIndex(of: window) else { return }

        let tabsToClose = tabGroup.windows.enumerated().filter { $0.offset > currentIndex }
        guard !tabsToClose.isEmpty else { return }
        // Leo: unsaved editor edits in those tabs are asked about first.
        if Self.leoDeferClose(of: tabsToClose.map(\.element), retry: { [weak self] in self?.closeTabsOnTheRight(sender) }) { return }

        // MARK: Leo -- hidden terminal rows' shells count (B-057).
        if !Self.leoAnyNeedsConfirmClose(tabsToClose.map(\.element)) {
            self.closeTabsOnTheRightImmediately()
            return
        }

        confirmClose(
            messageText: "Close Tabs on the Right?",
            informativeText: "At least one tab to the right still has a running process. If you close the tab the process will be killed."
        ) {
            self.closeTabsOnTheRightImmediately()
        }
    }

    @IBAction func returnToDefaultSize(_ sender: Any?) {
        guard let window, let defaultSize else { return }
        defaultSize.apply(to: window)
        // MARK: Leo -- the sidebar takes its stored width back (B-140, D-361).
        leoSession?.restoreStoredSidebarWidth()
    }

    @IBAction override func closeWindow(_ sender: Any?) {
        guard let window = window else { return }
        if Self.leoDeferClose(of: window.tabGroup?.windows ?? [window], retry: { [weak self] in self?.closeWindow(sender) }) { return }

        // We need to check all the windows in our tab group for confirmation
        // if we're closing the window. If we don't have a tabgroup for any
        // reason we check ourselves.
        let windows: [NSWindow] = window.tabGroup?.windows ?? [window]
        let confirmControllers = windows
            .compactMap({ $0.windowController as? TerminalController })
            // MARK: Leo -- hidden terminal rows' shells count (B-057).
            .filter(\.leoNeedsConfirmClose)
        guard
            !confirmControllers.isEmpty
        else {
            closeWindowImmediately()
            return
        }
        if confirmControllers.count == 1 {
            // We call confirmClose on the proper controller so the alert is
            // attached to the window that needs confirmation.
            confirmControllers[0].confirmClose(
                messageText: "Close Window?",
                informativeText: "All terminal sessions in this window will be terminated.",
            ) {
                self.closeWindowImmediately()
            }
            return
        }

        Task {
            let alert = NSAlert.reviewWindowsAlert(
                messageText: "You have \(confirmControllers.count) windows with running processes. Do you want to review these windows before closing?",
                terminateNowButtonTitle: "Close"
            )
            switch await alert.beginSheetModal(for: window) {
            case .alertFirstButtonReturn:
                await reviewWindows(confirmControllers, window: window)
            case .alertSecondButtonReturn:
                closeWindowImmediately()
            default:
                break
            }
        }
    }

    private func reviewWindows(_ controllers: [TerminalController], window: NSWindow) async {
        for controller in controllers {
            let response = await controller.confirmCloseAsync(
                messageText: "Close Window?",
                informativeText: "All terminal sessions in this window will be terminated.",
            )

            if [.OK, .alertFirstButtonReturn].contains(response) {
                // Close this tab
                controller.closeTabImmediately()
                continue
            } else {
                // Cancel the review
                return
            }
        }
    }

    @IBAction func toggleGhosttyFullScreen(_ sender: Any?) {
        guard let surface = focusedSurface?.surface else { return }
        ghostty.toggleFullscreen(surface: surface)
    }

    @IBAction func toggleTerminalInspector(_ sender: Any?) {
        guard let surface = focusedSurface?.surface else { return }
        ghostty.toggleTerminalInspector(surface: surface)
    }

    // MARK: - TerminalViewDelegate

    override func focusedSurfaceDidChange(to: Ghostty.SurfaceView?) {
        super.focusedSurfaceDidChange(to: to)
        // MARK: Leo -- the focused pane is saved with its row (B-332).
        window?.invalidateRestorableState()

        // We always cancel our event listener
        surfaceAppearanceCancellables.removeAll()

        // When our focus changes, we update our window appearance based on the
        // currently focused surface.
        guard let focusedSurface else { return }
        syncAppearance(focusedSurface.derivedConfig)

        // We also want to get notified of certain changes to update our appearance.
        focusedSurface.$derivedConfig
            .dropFirst()
            .sink { [weak self, weak focusedSurface] _ in self?.syncAppearanceOnPropertyChange(focusedSurface) }
            .store(in: &surfaceAppearanceCancellables)
        focusedSurface.$backgroundColor
            .dropFirst()
            .sink { [weak self, weak focusedSurface] _ in self?.syncAppearanceOnPropertyChange(focusedSurface) }
            .store(in: &surfaceAppearanceCancellables)
    }

    private func syncAppearanceOnPropertyChange(_ surface: Ghostty.SurfaceView?) {
        guard let surface else { return }
        DispatchQueue.main.async { [weak self, weak surface] in
            guard let surface else { return }
            guard let self else { return }
            guard self.focusedSurface == surface else { return }
            self.syncAppearance(surface.derivedConfig)
        }
    }

    // MARK: - Notifications

    @objc private func onMoveTab(notification: SwiftUI.Notification) {
        guard let target = notification.object as? Ghostty.SurfaceView else { return }
        guard target == self.focusedSurface else { return }
        guard let window = self.window else { return }

        // Get the move action
        guard let action = notification.userInfo?[Notification.Name.GhosttyMoveTabKey] as? Ghostty.Action.MoveTab else { return }
        guard action.amount != 0 else { return }

        // Determine our current selected index
        guard let windowController = window.windowController else { return }
        guard let tabGroup = windowController.window?.tabGroup else { return }
        guard let selectedWindow = tabGroup.selectedWindow else { return }
        let tabbedWindows = tabGroup.windows
        guard tabbedWindows.count > 0 else { return }
        guard let selectedIndex = tabbedWindows.firstIndex(where: { $0 == selectedWindow }) else { return }

        // Determine the final index we want to insert our tab
        let finalIndex: Int
        if action.amount < 0 {
            finalIndex = selectedIndex - min(selectedIndex, -action.amount)
        } else {
            let remaining: Int = tabbedWindows.count - 1 - selectedIndex
            finalIndex = selectedIndex + min(remaining, action.amount)
        }

        // If our index is the same we do nothing
        guard finalIndex != selectedIndex else { return }

        // Get our target window
        let targetWindow = tabbedWindows[finalIndex]

        // Moving tabs on macOS 26 RC causes very nasty visual glitches in the titlebar tabs.
        // I believe this is due to messed up constraints for our hacky tab bar. I'd like to
        // find a better workaround. For now, this improves things dramatically.
        //
        // Reproduction: titlebar tabs, create two tabs, "move tab left"
        if #available(macOS 26, *) {
            if window is TitlebarTabsTahoeTerminalWindow {
                tabGroup.removeWindow(selectedWindow)
                targetWindow.addTabbedWindowSafely(selectedWindow, ordered: action.amount < 0 ? .below : .above)
                DispatchQueue.main.async {
                    selectedWindow.makeKey()
                }

                return
            }
        }

        // Begin a group of window operations to minimize visual updates
        NSAnimationContext.beginGrouping()
        NSAnimationContext.current.duration = 0

        // Remove and re-add the window in the correct position
        tabGroup.removeWindow(selectedWindow)
        targetWindow.addTabbedWindowSafely(selectedWindow, ordered: action.amount < 0 ? .below : .above)

        // Ensure our window remains selected
        selectedWindow.makeKey()

        NSAnimationContext.endGrouping()
    }

    @objc private func onGotoTab(notification: SwiftUI.Notification) {
        guard let target = notification.object as? Ghostty.SurfaceView else { return }
        guard target == self.focusedSurface else { return }
        guard let window = self.window else { return }

        // Get the tab index from the notification
        guard let tabEnumAny = notification.userInfo?[Ghostty.Notification.GotoTabKey] else { return }
        guard let tabEnum = tabEnumAny as? ghostty_action_goto_tab_e else { return }
        let tabIndex: Int32 = tabEnum.rawValue

        guard let windowController = window.windowController else { return }
        guard let tabGroup = windowController.window?.tabGroup else { return }
        let tabbedWindows = tabGroup.windows

        // This will be the index we want to actual go to
        let finalIndex: Int

        // An index that is invalid is used to signal some special values.
        if tabIndex <= 0 {
            guard let selectedWindow = tabGroup.selectedWindow else { return }
            guard let selectedIndex = tabbedWindows.firstIndex(where: { $0 == selectedWindow }) else { return }

            if tabIndex == GHOSTTY_GOTO_TAB_PREVIOUS.rawValue {
                if selectedIndex == 0 {
                    finalIndex = tabbedWindows.count - 1
                } else {
                    finalIndex = selectedIndex - 1
                }
            } else if tabIndex == GHOSTTY_GOTO_TAB_NEXT.rawValue {
                if selectedIndex == tabbedWindows.count - 1 {
                    finalIndex = 0
                } else {
                    finalIndex = selectedIndex + 1
                }
            } else if tabIndex == GHOSTTY_GOTO_TAB_LAST.rawValue {
                finalIndex = tabbedWindows.count - 1
            } else {
                return
            }
        } else {
            // The configured value is 1-indexed.
            guard tabIndex >= 1 else { return }

            // If our index is outside our boundary then we use the max
            finalIndex = min(Int(tabIndex - 1), tabbedWindows.count - 1)
        }

        guard finalIndex >= 0 else { return }
        let targetWindow = tabbedWindows[finalIndex]
        targetWindow.makeKeyAndOrderFront(nil)
    }

    @objc private func onCloseTab(notification: SwiftUI.Notification) {
        guard let target = notification.object as? Ghostty.SurfaceView else { return }
        guard surfaceTree.contains(target) else { return }
        closeTab(self)
    }

    @objc private func onCloseOtherTabs(notification: SwiftUI.Notification) {
        guard let target = notification.object as? Ghostty.SurfaceView else { return }
        guard surfaceTree.contains(target) else { return }
        closeOtherTabs(self)
    }

    @objc private func onCloseTabsOnTheRight(notification: SwiftUI.Notification) {
        guard let target = notification.object as? Ghostty.SurfaceView else { return }
        guard surfaceTree.contains(target) else { return }
        closeTabsOnTheRight(self)
    }

    @objc private func onCloseWindow(notification: SwiftUI.Notification) {
        guard let target = notification.object as? Ghostty.SurfaceView else { return }
        guard surfaceTree.contains(target) else { return }
        closeWindow(self)
    }

    @objc private func onResetWindowSize(notification: SwiftUI.Notification) {
        guard let target = notification.object as? Ghostty.SurfaceView else { return }
        guard surfaceTree.contains(target) else { return }
        returnToDefaultSize(nil)
    }

    @objc private func onToggleFullscreen(notification: SwiftUI.Notification) {
        guard let target = notification.object as? Ghostty.SurfaceView else { return }
        guard target == self.focusedSurface else { return }

        // Get the fullscreen mode we want to toggle
        let fullscreenMode: FullscreenMode
        if let any = notification.userInfo?[Ghostty.Notification.FullscreenModeKey],
           let mode = any as? FullscreenMode {
            fullscreenMode = mode
        } else {
            Ghostty.logger.warning("no fullscreen mode specified or invalid mode, doing nothing")
            return
        }

        toggleFullscreen(mode: fullscreenMode)
    }

    struct DerivedConfig {
        let backgroundColor: Color
        let macosWindowButtons: Ghostty.MacOSWindowButtons
        let macosTitlebarStyle: Ghostty.Config.MacOSTitlebarStyle
        let maximize: Bool
        let windowPositionX: Int16?
        let windowPositionY: Int16?

        init() {
            self.backgroundColor = Color(NSColor.windowBackgroundColor)
            self.macosWindowButtons = .visible
            self.macosTitlebarStyle = .default
            self.maximize = false
            self.windowPositionX = nil
            self.windowPositionY = nil
        }

        init(_ config: Ghostty.Config) {
            self.backgroundColor = config.backgroundColor
            self.macosWindowButtons = config.macosWindowButtons
            self.macosTitlebarStyle = config.macosTitlebarStyle
            self.maximize = config.maximize
            self.windowPositionX = config.windowPositionX
            self.windowPositionY = config.windowPositionY
        }
    }
}

// MARK: NSMenuItemValidation

extension TerminalController {
    override func validateMenuItem(_ item: NSMenuItem) -> Bool {
        if let enabled = validateLeoEditorMenuItem(item) { return enabled }
        if let enabled = validateLeoEditorTabMenuItem(item) { return enabled }
        if let enabled = validateLeoRowMenuItem(item) { return enabled }
        if let enabled = validateLeoHistoryMenuItem(item) { return enabled }
        if let enabled = validateLeoBrowserMenuItem(item) { return enabled }
        if let enabled = validateLeoWorkspaceMenuItem(item) { return enabled }
        if let enabled = validateLeoToolMenuItem(item) { return enabled }
        if let enabled = validateLeoTitleMenuItem(item) { return enabled }
        switch item.action {
        // MARK: Leo
        case #selector(toggleLeoSidebar(_:)):
            return validateLeoSidebarMenuItem(item)

        case #selector(findLeoAgent(_:)):
            return validateFindLeoAgentMenuItem(item)

        case #selector(toggleSelectedLeoAgentPin(_:)):
            return validateLeoPinMenuItem(item)

        case #selector(moveSelectedLeoAgentToSection(_:)):
            return validateLeoMoveToSectionMenuItem(item)

        case #selector(makeSelectedLeoAgentFocus(_:)):
            return validateLeoMakeFocusMenuItem(item)

        case #selector(toggleLeoHideSubagents(_:)):
            return validateLeoHideSubagentsMenuItem(item)

        case #selector(showPreviousLeoChatImage(_:)):
            return canStepLeoChatImage(-1)

        case #selector(showNextLeoChatImage(_:)):
            return canStepLeoChatImage(1)

        case #selector(dockFocusedLeoPaneRight(_:)):
            return validateLeoDockMenuItem(item, edge: .right)

        case #selector(dockFocusedLeoPaneBelow(_:)):
            return validateLeoDockMenuItem(item, edge: .below)

        case #selector(toggleLeoAgentPane(_:)):
            return validateLeoAgentPaneMenuItem(item)

        case #selector(sortLeoAgentsByLastActivity(_:)):
            return validateLeoSortMenuItem(item, order: .lastActivity)

        case #selector(sortLeoAgentsByName(_:)):
            return validateLeoSortMenuItem(item, order: .name)

        case #selector(groupLeoAgentsByStatus(_:)):
            return validateLeoGroupMenuItem(item, groupBy: .status)

        case #selector(groupLeoAgentsByAttention(_:)):
            return validateLeoGroupMenuItem(item, groupBy: .attention)

        case #selector(newLeoAgent(_:)):
            return validateNewLeoAgentMenuItem(item)

        case #selector(attachSelectedLeoAgent(_:)):
            return validateLeoAttachMenuItem(item)

        case #selector(startSelectedLeoAgent(_:)):
            return validateLeoStartMenuItem(item)

        case #selector(stopSelectedLeoAgent(_:)):
            return validateLeoStopMenuItem(item)

        case #selector(restartSelectedLeoAgent(_:)):
            return validateLeoRestartMenuItem(item)

        case #selector(renameSelectedLeoAgent(_:)):
            return validateLeoRenameMenuItem(item)

        case #selector(viewLogsForSelectedLeoAgent(_:)):
            return validateLeoViewLogsMenuItem(item)

        case #selector(setTemplateForSelectedLeoAgent(_:)):
            return validateLeoSetTemplateMenuItem(item)

        case #selector(setEnvironmentsForSelectedLeoAgent(_:)):
            return validateLeoSetEnvironmentsMenuItem(item)

        case #selector(switchEnvironmentForSelectedLeoAgent(_:)):
            return validateLeoSwitchEnvironmentMenuItem(item)

        case #selector(deleteSelectedLeoAgent(_:)):
            return validateLeoDeleteMenuItem(item)

        case #selector(dismissSelectedLeoInboxItem(_:)):
            return validateLeoDismissInboxMenuItem(item)

        case #selector(duplicateSelectedLeoAgent(_:)):
            return validateLeoDuplicateMenuItem(item)

        case #selector(moveSelectedLeoAgent(_:)):
            return validateLeoMoveMenuItem(item, LeoMenuCommands.canMove)

        case #selector(copySelectedLeoAgent(_:)):
            return validateLeoMoveMenuItem(item, LeoMenuCommands.canCopy)

        case #selector(messageSelectedLeoAgent(_:)):
            return validateLeoMessageMenuItem()

        case #selector(interruptSelectedLeoAgent(_:)):
            return validateLeoControlMenuItem(\.canInterrupt)

        case #selector(compactSelectedLeoAgent(_:)):
            return validateLeoControlMenuItem(\.canCompact)

        case #selector(clearSelectedLeoAgent(_:)):
            return validateLeoControlMenuItem(\.canClear)

        case #selector(showLeoTerminal(_:)):
            return validateLeoViewMenuItem(item, .terminal)

        case #selector(showLeoChat(_:)):
            return validateLeoViewMenuItem(item, .chat)

        case #selector(jumpToNextLeoAgentNeedingAttention(_:)):
            return validateLeoJumpToAttentionMenuItem(item)

        case #selector(showLeoAgentNotificationSettings(_:)):
            return validateLeoManageHostsMenuItem(item)

        case #selector(reconnectLeo(_:)):
            return validateLeoReconnectMenuItem(item)

        case #selector(closeTabsOnTheRight):
            guard let window, let tabGroup = window.tabGroup else { return false }
            guard let currentIndex = tabGroup.windows.firstIndex(of: window) else { return false }
            return tabGroup.windows.indices.contains { $0 > currentIndex }

        case #selector(returnToDefaultSize):
            guard let window else { return false }

            // Native fullscreen windows can't revert to default size.
            if window.styleMask.contains(.fullScreen) {
                return false
            }

            // If we're fullscreen at all then we can't change size
            if fullscreenStyle?.isFullscreen ?? false {
                return false
            }

            // If our window is already the default size or we don't have a
            // default size, then disable.
            return defaultSize?.isChanged(for: window) ?? false

        default:
            return super.validateMenuItem(item)
        }
    }
}

// MARK: Default Size

extension TerminalController {
    /// The possible default sizes for a terminal. The size can't purely be known as a
    /// window frame because if we set `window-width/height` then it is based
    /// on content size.
    enum DefaultSize {
        /// A frame, set with `window.setFrame`
        case frame(NSRect)

        /// A content size, set with `window.setContentSize`
        case contentIntrinsicSize

        func isChanged(for window: NSWindow) -> Bool {
            switch self {
            case .frame(let rect):
                return window.frame != rect
            case .contentIntrinsicSize:
                guard let view = window.contentView else {
                    return false
                }

                return view.frame.size != view.intrinsicContentSize
            }
        }

        func apply(to window: NSWindow) {
            switch self {
            case .frame(let rect):
                window.setFrame(rect, display: true)
            case .contentIntrinsicSize:
                guard let size = window.contentView?.intrinsicContentSize else {
                    return
                }

                window.setContentSize(size)
                window.constrainToScreen()
            }
        }
    }

    private var defaultSize: DefaultSize? {
        if derivedConfig.maximize, let screen = window?.screen ?? NSScreen.main {
            // Maximize takes priority, we take up the full screen we're on.
            return .frame(screen.visibleFrame)
        } else if focusedSurface?.initialSize != nil {
            // Initial size as requested by the configuration (e.g. `window-width`)
            // takes next priority.
            return .contentIntrinsicSize
        } else {
            return nil
        }
    }
}
