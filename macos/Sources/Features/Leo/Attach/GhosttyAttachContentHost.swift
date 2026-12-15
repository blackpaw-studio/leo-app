import AppKit
import Combine
import GhosttyKit
import OSLog

@MainActor final class GhosttyAttachContentHost: AttachContentHost {
    private static let logger = Logger(subsystem: "studio.blackpaw.leo.macos", category: "leo")

    let lifecycleEvents: AsyncStream<AttachLifecycleEvent>
    private let continuation: AsyncStream<AttachLifecycleEvent>.Continuation
    private let registry: LeoWindowSessionRegistry
    private let requestConfigStore: LeoRequestConfigStore
    private var attachments: [AttachmentHandle: Attachment] = [:]
    private var focusObservers: [NSObjectProtocol] = []
    private var reportedFocus: AttachLifecycleEvent?
    private var reportedViewing: AttachmentHandle?
    private(set) var focusReportCount = 0
    private let appFocusState: @MainActor () -> AppFocusState
    /// B-056: what each window keeps attached but hidden. The pool asks
    /// `isRegisteredAgent`, not `isAgent`: it may only hold what it can
    /// reveal through a handle.
    private lazy var live = LeoLiveSurfaces(
        isAgent: { [weak self] in self?.isRegisteredAgent($0) ?? false },
        isTerminalRow: { [weak self] in self?.isTerminalRow($0) ?? false },
        isClient: { [weak self] in self?.isLiveAgent($0) ?? false },
        paneLeft: { [weak self] in self?.keptPaneLeft($0, heir: $1, remaining: $2) },
        letGo: { [weak self] in self?.closeHandles(in: $0) }
    )
    private var hiddenExitObservers: [NSObjectProtocol] = []
    /// How dispatch attaches that exited while hidden ended, until the
    /// coordinator reads it (`exitReport(for:)`).
    private var windowlessExits: [AttachmentHandle: AttachExitReport] = [:]
    private var windowCloseObservers: [LeoWindowID: NSObjectProtocol] = [:]
    /// B-107: handles whose window's surface tree changed since they were
    /// last reconciled, oldest first (`runPendingReconciles`).
    private var pendingReconciles: [PendingReconcile] = []
    /// B-108: Leo's own plain shells upstream took out of what their
    /// window shows (a split's close, an undo); one an undo or redo puts
    /// back gets its handle again (`restoreReturnedShells`).
    private var departed: [DepartedShell] = []

    /// Whether the app is active and which window is key. Injectable so
    /// tests can drive focus reports without the real app being frontmost.
    struct AppFocusState {
        var isActive: Bool
        var keyWindow: NSWindow?

        @MainActor static func current() -> AppFocusState {
            AppFocusState(isActive: NSApp.isActive, keyWindow: NSApp.keyWindow)
        }
    }

    init(
        registry: LeoWindowSessionRegistry,
        requestConfigStore: LeoRequestConfigStore,
        appFocusState: @escaping @MainActor () -> AppFocusState = AppFocusState.current
    ) {
        self.registry = registry
        self.requestConfigStore = requestConfigStore
        self.appFocusState = appFocusState
        (lifecycleEvents, continuation) = AsyncStream.makeStream()
        observeFocus()
        observeHiddenSurfaceExits()
    }

    deinit {
        continuation.finish()
        focusObservers.forEach { NotificationCenter.default.removeObserver($0) }
        hiddenExitObservers.forEach { NotificationCenter.default.removeObserver($0) }
        windowCloseObservers.values.forEach { NotificationCenter.default.removeObserver($0) }
    }

    /// `viewedHandle`, but only while that surface is the window's first
    /// responder: the controller keeps remembering `focusedSurface` after
    /// keyboard focus moves to the sidebar.
    var focusedHandle: AttachmentHandle? {
        let state = appFocusState()
        return focusedHandle(isActive: state.isActive, keyWindow: state.keyWindow)
    }

    /// Key window -> its controller -> `focusedSurface`, so a
    /// focused split counts, first responder or not. `nil` while the app is
    /// inactive.
    var viewedHandle: AttachmentHandle? {
        let state = appFocusState()
        return viewedHandle(isActive: state.isActive, keyWindow: state.keyWindow)
    }

    /// `focusedHandle` for the given app state (injectable for tests).
    func focusedHandle(isActive: Bool, keyWindow: NSWindow?) -> AttachmentHandle? {
        guard let handle = viewedHandle(isActive: isActive, keyWindow: keyWindow),
              attachments[handle]?.surface?.isFirstResponder == true else { return nil }
        return handle
    }

    /// `viewedHandle` for the given app state (injectable for tests).
    func viewedHandle(isActive: Bool, keyWindow: NSWindow?) -> AttachmentHandle? {
        guard isActive, let controller = keyWindow?.windowController as? BaseTerminalController,
              let surface = controller.focusedSurface else { return nil }
        return attachments.first { $0.value.controller === controller && $0.value.surface === surface }?.key
    }

    /// What `reportFocus` yields for the given app state. Deactivation (or
    /// the gap between one window resigning key and the next becoming key)
    /// suspends focus rather than moving it.
    func focusEvent(isActive: Bool, keyWindow: NSWindow?) -> AttachLifecycleEvent {
        guard isActive, let keyWindow else { return .focusSuspended }
        return .focusChanged(focusedHandle(isActive: true, keyWindow: keyWindow))
    }

    private func observeFocus() {
        let names: [Notification.Name] = [
            NSWindow.didBecomeKeyNotification, NSWindow.didResignKeyNotification,
            NSApplication.didBecomeActiveNotification, NSApplication.didResignActiveNotification,
            .leoFocusedSurfaceDidChange
        ]
        focusObservers = names.map { name in
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.reportFocus() }
            }
        }
        // A surface resigning first responder is told before the window's
        // `firstResponder` moves on, so read it on the next turn.
        focusObservers.append(NotificationCenter.default.addObserver(
            forName: .leoSurfaceFocusDidChange, object: nil, queue: .main
        ) { [weak self] _ in
            DispatchQueue.main.async { self?.reportFocus() }
        })
    }

    /// Viewing first: a `.focusChanged` onto an attachment implies it is
    /// viewed, so the two never disagree once both are delivered.
    private func reportFocus() {
        let viewing = viewedHandle
        if viewing != reportedViewing {
            reportedViewing = viewing
            yieldFocusReport(.viewingChanged(viewing))
        }
        let state = appFocusState()
        let event = focusEvent(isActive: state.isActive, keyWindow: state.keyWindow)
        guard event != reportedFocus else { return }
        reportedFocus = event
        yieldFocusReport(event)
    }

    private func yieldFocusReport(_ event: AttachLifecycleEvent) {
        focusReportCount += 1
        continuation.yield(event)
    }

    /// B-055: a row shown in `origin`'s one content area. The empty start
    /// screen is filled (sized as a new window's first surface); anything
    /// else -- one surface or a whole split tree -- is swapped out whole
    /// for the new surface, in the same window beside the same sidebar.
    func showInContent(command: String, workingDirectory: String?, origin: LeoWindowID, requestID: UUID) throws -> AttachmentHandle {
        runPendingReconciles()
        guard let controller = registry.controller(for: origin) else { throw GhosttyAttachContentHostError.originWindowClosed }
        if controller.surfaceTree.isEmpty {
            return try fillPlaceholder(command: command, workingDirectory: workingDirectory, origin: origin, surfaceID: nil, requestID: requestID)
        }
        let newView = try makeSurface(in: controller, command: command, workingDirectory: workingDirectory, requestID: requestID)
        let focused = controller.focusedSurface
        let displaced = controller.leoReplaceContent(with: SplitTree(view: newView), focusing: newView)
        let handle = try register(controller, surface: newView, isAgent: !command.isEmpty, isTerminalRow: command.isEmpty)
        retire(displaced, from: controller, focused: focused)
        selectShownTerminal(in: controller)
        Self.logger.log("showInContent requestID=\(requestID.uuidString, privacy: .public) replaced=\(Array(displaced).count)")
        return handle
    }

    /// B-056: shows the hidden tree holding `handle`'s surface again, in
    /// place of what its window shows -- the same `Ghostty.SurfaceView`s,
    /// so no new tmux client, and scrollback, scroll position and
    /// selection are as they were left. A row's layout comes back focused
    /// on the pane that had focus when it was switched away from (B-333).
    /// `false` when it isn't hidden (or nothing in it is still attached,
    /// and it was let go).
    func reveal(_ handle: AttachmentHandle) -> Bool {
        runPendingReconciles()
        guard let attachment = attachments[handle], let controller = attachment.controller,
              let surface = attachment.surface, controller.window != nil,
              let (tree, focus) = live.take(treeHolding: surface, in: handle.windowID) else { return false }
        let focused = controller.focusedSurface
        let displaced = controller.leoReplaceContent(with: tree, focusing: focus)
        retire(displaced, from: controller, focused: focused)
        reportExitedPanes(in: tree)
        selectShownTerminal(in: controller)
        Self.logger.log("reveal window=\(handle.windowID.rawValue.uuidString, privacy: .public) surfaces=\(Array(tree).count)")
        return true
    }

    /// B-056: lets go of the hidden tree holding `handle`'s surface; its
    /// tmux clients detach and its handles close. Shown content is left
    /// alone.
    func release(_ handle: AttachmentHandle) {
        guard let surface = attachments[handle]?.surface else { return }
        live.release(treeHolding: surface, in: handle.windowID)
    }

    /// A dispatch attach that ended while hidden in a pooled split: only
    /// its own surface goes, not the whole tree it shares with live panes.
    func releasePooledSurface(_ handle: AttachmentHandle) {
        guard let surface = attachments[handle]?.surface else { return }
        live.surfaceClosed(surface)
    }

    /// B-057: a terminal row's shell closed (⌘W, `exit`) -- whether it is
    /// still on screen or not: its close lands a turn late, or once a
    /// confirm is answered, so a reveal may have hidden it meanwhile.
    /// Shown, it closes on screen (`closeShownTerminal`); hidden, its
    /// whole layout is let go from the keep (B-333: its row's close asked
    /// about every busy pane) and nothing on screen changes (a selection on
    /// its row returns to what is shown, `removeTerminalRow`); already
    /// gone (Ghostty's close observer got there first), nothing happens.
    /// Any order of the two ends the same.
    func closeTerminal(_ handle: AttachmentHandle) {
        guard let (controller, surface) = liveSurface(handle) else { return }
        if controller.surfaceTree.contains(surface) { return closeShownTerminal(handle, surface: surface, in: controller) }
        guard live.discardKept(treeHolding: surface, in: handle.windowID) else { return }
        Self.logger.log("closeTerminal window=\(handle.windowID.rawValue.uuidString, privacy: .public) hidden=true")
    }

    /// The shown row's shell closed. Alone in the window: the nearest
    /// neighbouring row with a live hidden shell takes its place -- the
    /// same surface -- or, with none, the start screen does; the window
    /// stays. A row whose pane has unsaved edits (it closed without asking:
    /// its shell exited) leaves the start screen, with that pane (B-274). (A neighbour whose shell ended is let go on the way.) What
    /// closed is let go at once: its surfaces free their ptys, and its
    /// handles (so its row) close. With a split beside it, only its own
    /// pane closes (`closeShownPane`).
    private func closeShownTerminal(_ handle: AttachmentHandle, surface: Ghostty.SurfaceView, in controller: TerminalController) {
        guard case .leaf(let root)? = controller.surfaceTree.root, root === surface else {
            return closeShownPane(handle, surface: surface, in: controller)
        }
        guard let session = controller.leoSession else { return }
        let terminals = session.terminals
        let closing = controller.surfaceTree
        let keepsPane = session.panes.existingPane(for: .terminal(handle.surfaceID))?.hasUnsavedEdits == true
        if !keepsPane, let (tree, focus) = neighbourTree(of: handle, in: terminals) {
            controller.leoReplaceContent(with: tree, focusing: focus)
            reportExitedPanes(in: tree)
        } else {
            controller.leoShowStartScreen()
        }
        closing.forEach { controller.leoSession?.fillPlaceholder(surfaceID: $0.id) }
        closeHandles(in: closing)
        selectShownTerminal(in: controller)
        Self.logger.log("closeTerminal window=\(handle.windowID.rawValue.uuidString, privacy: .public) neighbour=\(!controller.surfaceTree.isEmpty)")
    }

    /// The shown row's shell closed with a split (⌘D) beside it: only its
    /// own pane closes, as a split's close does (undoable, focus moving
    /// on), and its handle with it. What is split beside it stays: a busy
    /// shell there is never closed without asking, and a plain shell left
    /// there carries the row on (B-082) -- the one upstream focuses next
    /// (B-107), worked out before the close moves focus.
    private func closeShownPane(_ handle: AttachmentHandle, surface: Ghostty.SurfaceView, in controller: TerminalController) {
        guard let node = controller.surfaceTree.root?.node(view: surface) else { return }
        let heir = controller.surfaceTree.leoFocusAfterClosing(node, focused: controller.focusedSurface)
        controller.closeSurface(node, withConfirmation: false)
        close(handle, handingOnItsRow: RowHandOn(heir: heir))
        selectShownTerminal(in: controller)
        Self.logger.log("closeTerminal window=\(handle.windowID.rawValue.uuidString, privacy: .public) pane=true")
    }

    /// B-333: `handle`'s row's layout -- what its window shows, or the
    /// hidden layout kept for it (its shell alone, if none is); `nil` for
    /// anything else.
    func terminalLayout(_ handle: AttachmentHandle) -> SplitTree<Ghostty.SurfaceView>? {
        guard let (controller, surface) = terminalRowSurface(handle) else { return nil }
        if controller.surfaceTree.contains(surface) { return controller.surfaceTree }
        return live.keptTree(holding: surface, in: handle.windowID) ?? SplitTree(view: surface)
    }

    /// B-333: the row's whole layout closes, its confirm answered. Shown,
    /// the panes beside its shell go first -- their handles closed, their
    /// shells ended -- and its shell then closes as a lone row's does: its
    /// neighbouring row, or the start screen, shows instead. Hidden, the
    /// whole layout is let go with the row. Already gone, nothing happens.
    func closeTerminalLayout(_ handle: AttachmentHandle) {
        guard let (controller, surface) = terminalRowSurface(handle) else { return }
        if controller.surfaceTree.contains(surface), controller.surfaceTree.isSplit {
            let others = controller.leoReplaceContent(with: SplitTree(view: surface), focusing: surface).filter { $0 !== surface }
            others.forEach { controller.leoSession?.fillPlaceholder(surfaceID: $0.id) }
            attachments.filter { entry in others.contains { $0 === entry.value.surface } }.keys.forEach { close($0) }
        }
        controller.leoSession?.terminals.closeRequested(handle.surfaceID)
    }

    /// The nearest neighbouring row's hidden tree that can be shown,
    /// taken to be shown, and the surface to focus in it.
    private func neighbourTree(
        of handle: AttachmentHandle,
        in terminals: LeoWindowTerminals
    ) -> (SplitTree<Ghostty.SurfaceView>, Ghostty.SurfaceView)? {
        for neighbour in terminals.list.neighbours(of: handle.surfaceID) {
            guard let surface = attachments[AttachmentHandle(surfaceID: neighbour, windowID: handle.windowID)]?.surface,
                  let taken = live.take(treeHolding: surface, in: handle.windowID) else { continue }
            return taken
        }
        return nil
    }

    /// B-333: whether a split in `window` -- ⌘D, ⇧⌘D, any `new_split` --
    /// goes straight to a new shell, as in a Ghostty tab: what it shows is
    /// a terminal row's layout. Anything holding an agent keeps the picker
    /// (D-212). Pending reconciles run first, so a row carried on in this
    /// very turn (B-082) counts.
    func splitsIntoShell(in window: LeoWindowID) -> Bool {
        runPendingReconciles()
        guard let controller = controller(in: window) else { return false }
        return LeoContentReplacement.splitsIntoShell(controller.surfaceTree.map {
            LeoContentReplacement.Shown(isAgent: isAgent($0), isTerminalRow: isTerminalRow($0), needsConfirmQuit: false)
        })
    }

    /// B-333: `surface`, a shell upstream just split into `window`'s row
    /// layout, joins it: a plain shell, not a row (the row owns the whole
    /// layout), which a switch hides with the row and an undo of its split
    /// can put back (B-108).
    func registerSplitShell(_ surface: Ghostty.SurfaceView, in window: LeoWindowID) {
        guard let controller = controller(in: window) else { return }
        do {
            _ = try register(controller, surface: surface, isAgent: false)
            Self.logger.log("registerSplitShell window=\(window.rawValue.uuidString, privacy: .public)")
        } catch {
            Self.logger.log("registerSplitShell failed error=\(String(describing: error), privacy: .public)")
        }
    }

    /// Whether closing `window` would kill a busy shell it keeps hidden in
    /// a terminal row's layout -- the row's own or one split beside it
    /// (B-333). A hidden agent detaches losslessly.
    func hiddenTerminalsNeedConfirmQuit(in window: LeoWindowID) -> Bool {
        live.keptSurfaces(in: window).contains { $0.needsConfirmQuit }
    }

    /// B-332: what `window` saves for restoring at launch: its terminal
    /// rows in sidebar order, each with its whole layout -- shown, or kept
    /// hidden -- less any pane that isn't a running plain shell, and the
    /// row it selects. Pending reconciles run first, so a row carried on
    /// in this very turn (B-082) is saved by the shell carrying it.
    func savedTerminals(in window: LeoWindowID) -> LeoTerminalsRestorableState {
        runPendingReconciles()
        guard let controller = controller(in: window), let terminals = controller.leoSession?.terminals else {
            return LeoTerminalsRestorableState(.init(rows: [], selectedRow: nil))
        }
        let layouts = terminals.rows.compactMap { terminalRowLayout(of: $0.id, in: window, of: controller) }
        return LeoTerminalsRestorableState(.snapshot(layouts, selected: terminals.selection, saving: isSavedPane))
    }

    private func terminalRowLayout(
        of row: UUID,
        in window: LeoWindowID,
        of controller: TerminalController
    ) -> LeoTerminalRowLayout<Ghostty.SurfaceView>? {
        guard let surface = attachments[AttachmentHandle(surfaceID: row, windowID: window)]?.surface else { return nil }
        if controller.surfaceTree.contains(surface) {
            return LeoTerminalRowLayout(row: surface, layout: controller.surfaceTree, focused: controller.focusedSurface)
        }
        return live.keptLayout(holding: surface, in: window).map { LeoTerminalRowLayout(row: surface, layout: $0.tree, focused: $0.focused) }
    }

    /// B-332: a pane saved with its row's layout: a plain shell Leo made,
    /// its process running. An agent's pane -- even one only titled after
    /// its agent -- reattaches through tmux instead.
    private func isSavedPane(_ surface: Ghostty.SurfaceView) -> Bool {
        !surface.processExited && !isAgent(surface) && attachments.values.contains { $0.surface === surface }
    }

    /// B-332: `rows`, restored at launch, become the rows of `controller`'s
    /// empty start screen, in order, each with its whole layout -- its own
    /// shell the row, the rest shells split beside it (B-333). Every
    /// layout is kept hidden as a switch keeps one, but `selected`'s (else
    /// the first row's), which shows, focused on the pane it had focused.
    /// Their surfaces, ids and titles are the saved ones; their shells are
    /// new. Returns the row shown; `nil` when none could be restored.
    @discardableResult
    func restoreTerminalRows(
        _ rows: [LeoTerminalsRestorableState.Row],
        selecting selected: UUID?,
        in controller: TerminalController
    ) -> UUID? {
        guard let window = controller.leoSession?.id, controller.surfaceTree.isEmpty else { return nil }
        let restored = rows.filter { restoreTerminalRow($0, in: controller) }.map(\.id)
        guard let shown = LeoTerminalsRestorableState.shownRow(of: restored, selected: selected) else { return nil }
        _ = reveal(AttachmentHandle(surfaceID: shown, windowID: window))
        selectShownTerminal(in: controller)
        Self.logger.log("restoreTerminalRows window=\(window.rawValue.uuidString, privacy: .public) rows=\(restored.count)")
        return shown
    }

    /// Shows `row`'s layout, registers its panes, and keeps what it
    /// displaced (the row restored before it) hidden. `false` when its
    /// shell couldn't be made a row: what it shows then goes with the next
    /// switch, as any shell with no row does.
    private func restoreTerminalRow(_ row: LeoTerminalsRestorableState.Row, in controller: TerminalController) -> Bool {
        guard let shell = row.layout.first(where: { $0.id == row.id }) else { return false }
        let focused = controller.focusedSurface
        let displaced = controller.leoReplaceContent(with: row.layout, focusing: row.layout.first { $0.id == row.focusedPane } ?? shell)
        let isRestored: Bool
        do {
            _ = try register(controller, surface: shell, isAgent: false, isTerminalRow: true)
            try row.layout.filter { $0 !== shell }.forEach { _ = try register(controller, surface: $0, isAgent: false) }
            isRestored = true
        } catch {
            Self.logger.log("restoreTerminalRow failed error=\(String(describing: error), privacy: .public)")
            isRestored = false
        }
        if !displaced.isEmpty { retire(displaced, from: controller, focused: focused) }
        return isRestored
    }

    /// Pending reconciles run first (B-172): a click on a row whose pane
    /// closed in the same turn finds the shell carrying it on, not none.
    /// The controller is looked up after, from the settled attachments.
    func selectShownTerminal(in window: LeoWindowID) {
        runPendingReconciles()
        guard let controller = controller(in: window) else { return }
        selectShownTerminal(in: controller)
    }

    /// The controller of `window`, the session its handles belong to.
    private func controller(in window: LeoWindowID) -> TerminalController? {
        attachments.first { $0.key.windowID == window }?.value.controller ?? registry.controller(for: window)
    }

    /// The window's sidebar selects the terminal row it now shows, or --
    /// showing an agent, or the start screen -- none.
    private func selectShownTerminal(in controller: TerminalController) {
        guard let terminals = controller.leoSession?.terminals else { return }
        terminals.select(controller.surfaceTree.first { terminals.contains($0.id) }?.id)
    }

    func confirmReplacingContent(origin: LeoWindowID) async -> Bool {
        runPendingReconciles()
        guard let controller = registry.controller(for: origin) else { return true }
        // B-274: a pane a closed row left on the start screen is closed
        // first, asking about its unsaved edits.
        if let panes = controller.leoSession?.panes, panes.activeKey == .startScreen {
            guard await panes.leaveOrphanedStartScreen() else { return false }
        }
        let shown = controller.surfaceTree.map {
            LeoContentReplacement.Shown(
                name: $0.leoPaneName, isAgent: isAgent($0), isTerminalRow: isTerminalRow($0), needsConfirmQuit: $0.needsConfirmQuit
            )
        }
        guard LeoContentReplacement.needsConfirmation(shown) else { return true }
        let response = await controller.confirmCloseAsync(
            messageText: LeoContentReplacement.messageText(shown),
            informativeText: LeoContentReplacement.informativeText,
            confirmButtonTitle: LeoContentReplacement.confirmButtonTitle
        )
        // `nil`: another alert is already up on this window -- don't close.
        return response.map { [.alertFirstButtonReturn, .OK].contains($0) } ?? false
    }

    /// What leaves the content area on a switch goes into the window's
    /// live pool (B-056), and whatever no longer fits -- or holds no live
    /// attach, like a plain shell -- is let go: nothing holds its surfaces
    /// then, so each frees its Ghostty surface and pty, an attach's tmux
    /// client detaches, and its handle is reported `.closed`. Hidden
    /// exited panes stop counting as placeholders (`reveal` reports them
    /// again).
    /// `focused`: the pane that had focus before the switch, which a row's
    /// layout comes back focused on (B-333).
    private func retire(
        _ displaced: SplitTree<Ghostty.SurfaceView>,
        from controller: TerminalController,
        focused: Ghostty.SurfaceView?
    ) {
        displaced.forEach { controller.leoSession?.fillPlaceholder(surfaceID: $0.id) }
        guard let window = controller.leoSession?.id else { return }
        live.hide(displaced, in: window, showing: controller.surfaceTree, focused: focused)
    }

    /// A new attach in `controller`'s content area may leave its window
    /// over capacity; the least recently viewed hidden trees go.
    private func trimLivePool(of controller: TerminalController) {
        guard let window = controller.leoSession?.id else { return }
        live.trim(window, showing: controller.surfaceTree)
    }

    /// A pane that exited while hidden got no child-exited message (Ghostty
    /// shows none off screen), and one that exited while shown lost its
    /// placeholder when hidden: either way it is reported again now.
    private func reportExitedPanes(in tree: SplitTree<Ghostty.SurfaceView>) {
        for (handle, attachment) in attachments where attachment.isAgent {
            guard let surface = attachment.surface, tree.contains(where: { $0 === surface }), surface.processExited else { continue }
            continuation.yield(.processExited(handle))
        }
    }

    /// Registered as an agent attach (live or exited): a handle reaches
    /// it, so the pool can hide it and reveal it again. The one
    /// handle-backed primitive; `isAgent` builds on it.
    private func isRegisteredAgent(_ surface: Ghostty.SurfaceView) -> Bool {
        attachments.values.contains { $0.isAgent && $0.surface === surface }
    }

    /// Is this an agent at all: registered, or still titled after one
    /// (`leoAgentName`, B-052) -- as upstream's Undo of Close Terminal puts
    /// a surface back after its handle closed. Either signal alone counts
    /// for asking before replacing it and for blocking adoption (B-082).
    /// Not for the pool: no handle can reveal a name-only surface, so
    /// pooling it would leave a tmux client a new attach duplicates.
    private func isAgent(_ surface: Ghostty.SurfaceView) -> Bool {
        surface.leoAgentName != nil || isRegisteredAgent(surface)
    }

    /// A terminal row's own shell (B-057).
    private func isTerminalRow(_ surface: Ghostty.SurfaceView) -> Bool {
        attachments.values.contains { $0.isTerminalRow && $0.surface === surface }
    }

    /// A tmux client the pool counts: a live registered agent surface (not
    /// a plain shell, not exited).
    private func isLiveAgent(_ surface: Ghostty.SurfaceView) -> Bool {
        !surface.processExited && isRegisteredAgent(surface)
    }

    /// The handles of every surface in `tree` (which the pool let go) close.
    private func closeHandles(in tree: SplitTree<Ghostty.SurfaceView>) {
        let handles = attachments.filter { entry in tree.contains { $0 === entry.value.surface } }.keys
        handles.forEach { close($0) }
    }

    /// B-333: `pane` left a row's hidden layout (its process ended), and
    /// `remaining` stays kept. Its handle closes; the row's own pane hands
    /// its row on to `heir` there, the pane the layout focuses next (B-082).
    private func keptPaneLeft(_ pane: Ghostty.SurfaceView, heir: Ghostty.SurfaceView?, remaining: SplitTree<Ghostty.SurfaceView>) {
        guard let (handle, attachment) = attachments.first(where: { $0.value.surface === pane }) else { return }
        // B-332: the layout its window saves changed.
        attachment.controller?.window?.invalidateRestorableState()
        close(handle, handingOnItsRow: attachment.isTerminalRow ? RowHandOn(heir: heir, layout: remaining) : nil)
    }

    /// A hidden surface's process ending reaches no controller: Ghostty
    /// shows no exit message off screen (Leo posts
    /// `.leoWindowlessChildExited` instead), and a close request (when
    /// Ghostty closes on exit) names a surface in no tree. The host takes
    /// both -- on the next turn: both arrive from inside libghostty's
    /// handling of that very surface, which must not be freed under it.
    ///
    /// A dispatch attach exiting while hidden: Ghostty gave it no exit
    /// message, and the pool is about to let it go (`.closed`, which says
    /// nothing of how it ended). Keep what it said and code now, while its
    /// screen is still readable, and report the exit ahead of the close, so
    /// a failed attach is reported however it got hidden.
    private func recordWindowlessExit(of surface: Ghostty.SurfaceView?, exitCode: Int?) {
        guard let surface, surface.leoWatchingDispatch, let exitCode,
              let handle = attachments.first(where: { $0.value.surface === surface })?.key else { return }
        windowlessExits[handle] = AttachExitReport(code: exitCode, screenText: surface.cachedVisibleContents.get())
        continuation.yield(.processExited(handle))
    }

    /// Whose a close request is, is decided when it arrives: a terminal
    /// row's shell hidden then gets no controller's close, so -- its
    /// process having ended -- its row closes the way ⌘W's does
    /// (`closeRequested`), which holds whether a reveal has shown it by the
    /// next turn, it is still hidden, or it is already gone. A pane still
    /// in a row's hidden layout by then only leaves it (B-333). Anything
    /// else hidden is the pool's.
    private func observeHiddenSurfaceExits() {
        let center = NotificationCenter.default
        hiddenExitObservers = [
            center.addObserver(forName: Ghostty.Notification.ghosttyCloseSurface, object: nil, queue: .main) { [weak self] notification in
                guard let surface = notification.object as? Ghostty.SurfaceView else { return }
                let processEnded = notification.userInfo?["process_alive"] as? Bool == false
                MainActor.assumeIsolated {
                    let hiddenRow = self?.hiddenTerminalRow(surface)
                    DispatchQueue.main.async { [weak surface] in
                        guard let surface else { return }
                        self?.handleCloseRequest(of: surface, hiddenRow: hiddenRow, processEnded: processEnded)
                    }
                }
            },
            center.addObserver(forName: .leoWindowlessChildExited, object: nil, queue: .main) { [weak self] notification in
                let surface = notification.object as? Ghostty.SurfaceView
                let exitCode = notification.userInfo?[LeoWindowlessChildExit.exitCodeKey] as? Int
                MainActor.assumeIsolated { self?.recordWindowlessExit(of: surface, exitCode: exitCode) }
                DispatchQueue.main.async { self?.live.dropDead() }
            },
        ]
    }

    /// A close request for `surface`, a turn after it arrived. Its process
    /// ended and it is still in a row's hidden layout: it leaves the
    /// layout, and the rest stays -- its row handed on when it was the
    /// row's own shell, or let go with the last pane (B-333). Otherwise,
    /// not a hidden row's: the pool's. A hidden row's whose process lives
    /// -- nothing reaches a hidden shell to ask that -- is left be: only
    /// its row's close or its exit ends a kept shell (D-111).
    private func handleCloseRequest(of surface: Ghostty.SurfaceView, hiddenRow: AttachmentHandle?, processEnded: Bool) {
        if processEnded, live.keptPaneEnded(surface) { return }
        guard let hiddenRow else {
            live.surfaceClosed(surface)
            return
        }
        guard processEnded else { return }
        requestClose(of: hiddenRow)
    }

    /// The terminal row whose shell `surface` is, while no controller
    /// shows it.
    private func hiddenTerminalRow(_ surface: Ghostty.SurfaceView) -> AttachmentHandle? {
        guard let handle = attachments.first(where: { $0.value.isTerminalRow && $0.value.surface === surface })?.key,
              !isShown(handle) else { return nil }
        return handle
    }

    /// Closes `handle`'s row as its controller's close does: through its
    /// window's terminals, so the coordinator hears of it (nothing, once
    /// the row is gone).
    private func requestClose(of handle: AttachmentHandle) {
        attachments[handle]?.controller?.leoSession?.terminals.closeRequested(handle.surfaceID)
    }

    private func makeSurface(
        in controller: TerminalController,
        command: String,
        workingDirectory: String?,
        requestID: UUID
    ) throws -> Ghostty.SurfaceView {
        try makeSurface(in: controller, configuration: configuration(command: command, workingDirectory: workingDirectory, requestID: requestID))
    }

    private func makeSurface(in controller: TerminalController, configuration: Ghostty.SurfaceConfiguration) throws -> Ghostty.SurfaceView {
        guard let ghosttyApp = controller.ghostty.app else { throw GhosttyAttachContentHostError.noTerminalWindow }
        let view = Ghostty.SurfaceView(ghosttyApp, baseConfig: configuration)
        guard view.surface != nil else { throw GhosttyAttachContentHostError.surfaceUnavailable }
        return view
    }

    func openWindow(command: String, workingDirectory: String?, requestID: UUID) throws -> AttachmentHandle {
        guard let ghostty = TerminalController.preferredParent?.ghostty else { throw GhosttyAttachContentHostError.noTerminalWindow }
        let controller = TerminalController.newWindow(
            ghostty,
            withBaseConfig: configuration(command: command, workingDirectory: workingDirectory, requestID: requestID)
        )
        guard let surface = controller.surfaceTree.first else { throw GhosttyAttachContentHostError.surfaceUnavailable }
        let handle = try register(controller, surface: surface, isAgent: !command.isEmpty, isTerminalRow: command.isEmpty)
        selectShownTerminal(in: controller)
        return handle
    }

    /// Always creates a new split off `sourceSurface`, even if that surface
    /// already has other splits -- `.split` never reuses (see
    /// `AttachContentHost.openSplit`).
    func openSplit(
        command: String,
        workingDirectory: String?,
        origin: LeoWindowID,
        sourceSurface: UUID,
        direction: LeoSplitDirection,
        requestID: UUID
    ) throws -> AttachmentHandle {
        Self.logger.log("openSplit requestID=\(requestID.uuidString, privacy: .public) origin=\(origin.rawValue.uuidString, privacy: .public)")
        do {
            guard let controller = registry.controller(for: origin) else { throw GhosttyAttachContentHostError.originWindowClosed }
            guard let sourceView = controller.surfaceTree.first(where: { $0.id == sourceSurface }) else {
                throw GhosttyAttachContentHostError.splitSourceUnavailable
            }
            guard let newView = controller.leoCreateSplit(
                at: sourceView,
                direction: leoSplitTreeDirection(for: direction),
                baseConfig: configuration(command: command, workingDirectory: workingDirectory, requestID: requestID)
            ) else { throw GhosttyAttachContentHostError.cannotOpenSplit }
            // B-087: the split's focus move is still pending (it waits for
            // SwiftUI to put `newView` in the window), and the palette that
            // asked for it is the key window. Making the split hands the
            // source pane to a new container view, which leaves the window
            // itself first responder; when the palette closes and this
            // window becomes key, `windowDidBecomeKey` focuses
            // `focusedSurface` -- still the source pane, which then wins.
            // Naming the new split here, as `leoReplaceContent` does for a
            // swap, makes both moves land on it.
            controller.focusedSurface = newView
            let handle = try register(controller, surface: newView, isAgent: !command.isEmpty)
            trimLivePool(of: controller)
            Self.logger.log("openSplit requestID=\(requestID.uuidString, privacy: .public) result=success")
            return handle
        } catch {
            Self.logger.log("openSplit requestID=\(requestID.uuidString, privacy: .public) result=failure error=\(String(describing: error), privacy: .public)")
            throw error
        }
    }

    /// Replaces the origin window's empty surface tree with a freshly
    /// created attach surface. Refuses (throws) if the tree is not empty --
    /// there is nothing to "fill" otherwise, and this must never clobber a
    /// live split.
    func fillPlaceholder(command: String, workingDirectory: String?, origin: LeoWindowID, surfaceID: UUID?, requestID: UUID) throws -> AttachmentHandle {
        Self.logger.log("fillPlaceholder requestID=\(requestID.uuidString, privacy: .public) origin=\(origin.rawValue.uuidString, privacy: .public)")
        do {
            guard let controller = registry.controller(for: origin) else { throw GhosttyAttachContentHostError.originWindowClosed }
            if surfaceID == nil { guard controller.surfaceTree.isEmpty else { throw GhosttyAttachContentHostError.placeholderNotEmpty } }
            // B-145: the empty start screen's first surface takes what it
            // held, if its request brought nothing of its own.
            let newView = try makeSurface(in: controller, configuration: configuration(
                command: command, workingDirectory: workingDirectory, requestID: requestID,
                fillingStartScreenOf: surfaceID == nil ? origin : nil
            ))

            if let surfaceID {
                guard let oldView = controller.surfaceTree.first(where: { $0.id == surfaceID }) else {
                    throw GhosttyAttachContentHostError.placeholderUnavailable
                }
                // No undo: it would resurrect the dead `oldView` (the
                // surface that just exited) into a live split. Focus is
                // moved the same way `replaceSurfaceTree` does it for its
                // `newView` argument.
                try swapInPlace(oldView, for: newView, in: controller, unavailable: .placeholderUnavailable)
                controller.focusedSurface = newView
                DispatchQueue.main.async {
                    Ghostty.moveFocus(to: newView, from: oldView)
                }
                controller.leoSession?.fillPlaceholder(surfaceID: surfaceID)
                // Routed through `close(_:)` -- not a direct
                // `attachments.removeValue(forKey:)` -- so the coordinator's
                // `.closed` handling (identityByHandle/handlesByIdentity/
                // inactive cleanup) actually runs for the replaced handle.
                // Safe regardless of ordering relative to the new handle:
                // `close(_:)` only touches `attachments`/the lifecycle
                // continuation, and `previousHandles` is keyed by
                // `oldView.id` (`surfaceID`), never the new handle's key
                // (`newView.id`), so there is no risk of it clobbering the
                // surface just installed above.
                let previousHandles = attachments.keys.filter { $0.surfaceID == surfaceID }
                previousHandles.forEach { close($0) }
            } else {
            // Assigned directly (not via `replaceSurfaceTree`, which always
            // registers an undo action -- even with a nil `undoAction` -- and
            // would let "undo" reopen a placeholder that was never a real
            // close). The `didSet` observer this triggers is the normal
            // non-init path, so `surfaceTreeDidChange`'s empty-tree-closes-
            // window guard doesn't fire here (this transition is empty -> non-empty).
            let isFirstContent = !controller.leoHasShownContent
            controller.surfaceTree = SplitTree(view: newView)
            requestConfigStore.releaseStartScreen(origin)
            controller.focusedSurface = newView
            controller.focusSurface(newView)
            if isFirstContent {
                // `windowDidLoad` ran once already, with no surface, so its
                // default-size logic (which depends on `focusedSurface`) was
                // a no-op -- and the placeholder-creation undo (a plain "close
                // if still empty") no longer applies now that there's real
                // content. A window already on screen keeps its size
                // (B-086); only one not yet shown is sized here.
                controller.leoApplyInitialSize()
                controller.leoRegisterFilledPlaceholderUndo()
            } else {
                // B-057: a start screen its last terminal row left keeps
                // the window's size.
                controller.leoMarkFilled()
            }
            }

            let handle = try register(controller, surface: newView, isAgent: !command.isEmpty, isTerminalRow: surfaceID == nil && command.isEmpty)
            trimLivePool(of: controller)
            selectShownTerminal(in: controller)
            Self.logger.log("fillPlaceholder requestID=\(requestID.uuidString, privacy: .public) result=success")
            return handle
        } catch {
            Self.logger.log("fillPlaceholder requestID=\(requestID.uuidString, privacy: .public) result=failure error=\(String(describing: error), privacy: .public)")
            throw error
        }
    }

    /// B-270: the new surface starts from the old one's configuration (as
    /// a split off it would: font size and the like), with the attach's
    /// command over it. The old surface leaves the tree with no undo, and
    /// nothing else holds it, so it frees and its tmux client ends. Its
    /// Ghostty-side scrollback and selection go with it; tmux's history
    /// is redrawn by the new client.
    func reattachInPlace(_ handle: AttachmentHandle, command: String, workingDirectory: String?) throws -> AttachmentHandle {
        runPendingReconciles()
        guard let (controller, oldView) = liveSurface(handle), controller.surfaceTree.contains(oldView) else {
            throw GhosttyAttachContentHostError.attachNotShown
        }
        let inherited = oldView.surface.map {
            Ghostty.SurfaceConfiguration(from: ghostty_surface_inherited_config($0, GHOSTTY_SURFACE_CONTEXT_SPLIT))
        }
        let newView = try makeSurface(
            in: controller,
            configuration: attachConfiguration(inherited ?? Ghostty.SurfaceConfiguration(), command: command, workingDirectory: workingDirectory)
        )
        let wasFocused = controller.focusedSurface === oldView
        let hadKeyboard = oldView.isFirstResponder
        try swapInPlace(oldView, for: newView, in: controller, unavailable: .attachNotShown)
        if wasFocused { controller.focusedSurface = newView }
        if hadKeyboard { Ghostty.moveFocus(to: newView) }
        let replacement = try register(controller, surface: newView, isAgent: true)
        close(handle)
        Self.logger.log("reattachInPlace window=\(handle.windowID.rawValue.uuidString, privacy: .public)")
        return replacement
    }

    /// Puts `newView` in `oldView`'s slot of what `controller` shows; the
    /// rest of a split stays. Assigned directly, not via
    /// `replaceSurfaceTree`, which always registers an undo action -- even
    /// with a nil `undoAction` -- that would put `oldView` back.
    private func swapInPlace(
        _ oldView: Ghostty.SurfaceView,
        for newView: Ghostty.SurfaceView,
        in controller: TerminalController,
        unavailable: GhosttyAttachContentHostError
    ) throws {
        guard let oldNode = controller.surfaceTree.root?.node(view: oldView) else { throw unavailable }
        controller.surfaceTree = try controller.surfaceTree.replacing(node: oldNode, with: .leaf(view: newView))
    }

    func focus(_ handle: AttachmentHandle) {
        guard let attachment = attachments[handle], let controller = attachment.controller, let surface = attachment.surface,
              controller.surfaceTree.contains(surface), let window = controller.window else { return }
        if window.isMiniaturized { window.deminiaturize(nil) }
        window.makeKeyAndOrderFront(nil)
        guard let session = controller.leoSession else { return Ghostty.moveFocus(to: surface) }
        // A terminal covered by chat must not take the keyboard.
        session.routeTerminalFocus { Ghostty.moveFocus(to: surface, isAllowed: $0) }
    }

    func rebirthPlaceholder(for handle: AttachmentHandle) {
        guard let attachment = attachments[handle], let controller = attachment.controller,
              let surface = attachment.surface, controller.surfaceTree.contains(surface) else { return }
        controller.leoSession?.rebirthPlaceholder(surfaceID: handle.surfaceID)
        Ghostty.moveFocus(to: surface)
    }

    func discardEmptyPlaceholder(origin: LeoWindowID) {
        guard let controller = registry.controller(for: origin),
              Self.startScreenState(of: controller)?.isUntouched == true else { return }
        Self.logger.log("discardEmptyPlaceholder origin=\(origin.rawValue.uuidString, privacy: .public)")
        // The same close an emptied tree takes -- no undo: there is
        // nothing in a blank start screen to bring back. On the next turn:
        // a sidebar click (B-050) asks from inside that window's own mouse
        // event, which AppKit is still delivering to it.
        DispatchQueue.main.async { [weak controller] in
            guard let controller, Self.startScreenState(of: controller)?.isUntouched == true else { return }
            controller.window?.close()
        }
    }

    /// `nil` for a window with no Leo session (no start screen at all).
    /// The editor and browser count by what they show, in any row's pane
    /// (B-274): their views exist in every window once its split view is
    /// built, open or not.
    private static func startScreenState(of controller: TerminalController) -> LeoStartScreenState? {
        guard let session = controller.leoSession else { return nil }
        return LeoStartScreenState(
            // A start screen the window's last terminal row left isn't new.
            isUnfilledPlaceholder: controller.leoIsUnfilledPlaceholder && !controller.leoHasShownContent,
            hasTerminal: !controller.surfaceTree.isEmpty,
            isEditorOpen: session.panes.all.contains(where: \.hasOpenEditors),
            isBrowserOpen: session.panes.all.contains { $0.browser.isOpen }
        )
    }

    /// Shown, or hidden in its window's live pool (B-056): either way its
    /// tmux client is attached.
    func isOpen(_ handle: AttachmentHandle) -> Bool {
        guard let (controller, surface) = liveSurface(handle) else { return false }
        return controller.surfaceTree.contains(surface) || live.contains(surface, in: handle.windowID)
    }

    func openHandle(ofSurface surfaceID: UUID) -> AttachmentHandle? {
        // A move's handle follows on the turn after its trees changed: run
        // that reconcile now, as a swap does (D-277), so it is found there.
        runPendingReconciles()
        return attachments.keys.first { $0.surfaceID == surfaceID && isOpen($0) }
    }

    /// What `window` keeps hidden (tests and diagnostics).
    func hiddenSurfaces(in window: LeoWindowID) -> [Ghostty.SurfaceView] { live.hiddenSurfaces(in: window) }

    func isShown(_ handle: AttachmentHandle) -> Bool {
        guard let (controller, surface) = liveSurface(handle) else { return false }
        return controller.surfaceTree.contains(surface)
    }

    func visibleText(for handle: AttachmentHandle) -> String? {
        guard let surface = attachments[handle]?.surface, surface.childExitedMessage == nil else { return nil }
        return surface.cachedVisibleContents.get()
    }

    func shownHandle(in window: LeoWindowID) -> AttachmentHandle? {
        guard let controller = registry.controller(for: window) else { return nil }
        let shown = controller.surfaceTree.compactMap { surface in
            attachments.first { $0.key.windowID == window && $0.value.surface === surface }
        }
        return (shown.first { $0.value.isTerminalRow } ?? shown.first)?.key
    }

    /// `handle`'s terminal row shell, shown or hidden, and its window's
    /// controller; `nil` for an agent or anything gone (B-177).
    func terminalRowSurface(_ handle: AttachmentHandle) -> (TerminalController, Ghostty.SurfaceView)? {
        guard attachments[handle]?.isTerminalRow == true else { return nil }
        return liveSurface(handle)
    }

    private func liveSurface(_ handle: AttachmentHandle) -> (TerminalController, Ghostty.SurfaceView)? {
        guard let attachment = attachments[handle], let controller = attachment.controller,
              let surface = attachment.surface, controller.window != nil else { return nil }
        return (controller, surface)
    }

    /// Titles `handle`'s surface after its agent (B-052). The name stays on
    /// that surface -- through the exited placeholder -- until the slot is
    /// refilled with a new surface.
    func setAgentName(_ handle: AttachmentHandle, name: String) {
        attachments[handle]?.surface?.leoAgentName = name
    }

    func markDispatch(_ handle: AttachmentHandle, readOnly: Bool) {
        guard let surface = attachments[handle]?.surface else { return }
        surface.leoWatchingDispatch = true
        surface.leoDispatchReadOnly = readOnly
    }

    /// The exit code Ghostty reported, with the last line the process left
    /// on screen (a failed `leo dispatch attach` prints why there).
    func exitReport(for handle: AttachmentHandle) -> AttachExitReport? {
        if let surface = attachments[handle]?.surface, let exited = surface.childExitedMessage {
            return AttachExitReport(code: exited.exitCode, screenText: surface.cachedVisibleContents.get())
        }
        return windowlessExits.removeValue(forKey: handle)
    }

    /// Starts from the inherited config stashed for this request (if any --
    /// see `LeoRequestConfigStore`), then overlays `command`/`workingDirectory`
    /// /a cleared `environmentVariables` on top exactly as before, but only
    /// for an actual attach (`command` non-empty). A plain shell
    /// (`command == ""`) has nothing to overlay, so the inherited config
    /// (or a fresh default if there wasn't one) is used as-is -- clearing
    /// its `workingDirectory`/`environmentVariables` unconditionally would
    /// have silently dropped the very thing this is meant to preserve.
    /// A surface filling `startScreen`'s empty start screen falls back to
    /// what it holds (B-145).
    private func configuration(
        command: String, workingDirectory: String?, requestID: UUID, fillingStartScreenOf startScreen: LeoWindowID? = nil
    ) -> Ghostty.SurfaceConfiguration {
        let inherited = requestConfigStore.consume(for: requestID) ?? startScreen.flatMap(requestConfigStore.heldConfig(forStartScreen:))
        return attachConfiguration(inherited ?? Ghostty.SurfaceConfiguration(), command: command, workingDirectory: workingDirectory)
    }

    /// `base` with an attach's `command` over it; a plain shell's
    /// (`command == ""`) is `base` as it is.
    private func attachConfiguration(
        _ base: Ghostty.SurfaceConfiguration,
        command: String,
        workingDirectory: String?
    ) -> Ghostty.SurfaceConfiguration {
        var configuration = base
        guard !command.isEmpty else { return configuration }
        configuration.command = command
        configuration.workingDirectory = workingDirectory
        configuration.environmentVariables = [:]
        return configuration
    }

    /// Registers `surface` -- the exact surface the caller just created --
    /// as the destination for a new `AttachmentHandle`. Deliberately takes
    /// the surface explicitly rather than falling back to
    /// `controller.focusedSurface ?? controller.surfaceTree.first`: for a
    /// split, the controller may already own other surfaces, and focus can
    /// lag the insertion by a runloop turn, so either fallback can resolve
    /// to the wrong (pre-existing) surface.
    ///
    /// B-057: a plain shell shown as a window's whole content is a terminal
    /// row in that window's sidebar, titled by its terminal.
    private func register(
        _ controller: TerminalController,
        surface: Ghostty.SurfaceView,
        isAgent: Bool,
        isTerminalRow: Bool = false
    ) throws -> AttachmentHandle {
        guard let session = controller.leoSession, controller.surfaceTree.contains(surface) else {
            throw GhosttyAttachContentHostError.surfaceUnavailable
        }
        let handle = AttachmentHandle(surfaceID: surface.id, windowID: session.id)
        let attachment = Attachment(controller: controller, surface: surface, isAgent: isAgent, isTerminalRow: isTerminalRow)
        attachments[handle] = attachment
        if isTerminalRow { addTerminalRow(surface, to: session.terminals, cancellables: &attachment.cancellables) }
        if !isAgent { followSavedState(of: surface, in: controller, cancellables: &attachment.cancellables) }

        // `@Published` tells before it sets (willSet): the controller still
        // holds the old tree here. Read it rather than keep it (a `scan`
        // would hold every closed surface until the next change).
        controller.$surfaceTree
            .dropFirst()
            .sink { [weak self, weak controller] new in
                guard let controller else { return }
                self?.surfaceTreeChanged(for: handle, from: controller.surfaceTree, to: new)
            }
            .store(in: &attachment.cancellables)
        surface.$childExitedMessage
            .dropFirst()
            .compactMap { $0 }
            .prefix(1)
            .sink { [weak self] _ in self?.continuation.yield(.processExited(handle)) }
            .store(in: &attachment.cancellables)
        observeClose(of: controller, as: session.id)
        // Focus may already be on the new surface (no later notification).
        DispatchQueue.main.async { [weak self] in self?.reportFocus() }
        return handle
    }

    private func addTerminalRow(
        _ surface: Ghostty.SurfaceView,
        to terminals: LeoWindowTerminals,
        cancellables: inout Set<AnyCancellable>
    ) {
        terminals.add(surface.id, title: surface.title)
        followTitle(of: surface, in: terminals, cancellables: &cancellables)
    }

    /// B-332: a plain shell's working directory and title are saved with
    /// its row's layout, so its window's saved state goes stale as they
    /// change. Only marked stale: AppKit saves later, so a title that
    /// changes ~10 times a second (a spinner) costs no encoding.
    private func followSavedState(
        of surface: Ghostty.SurfaceView,
        in controller: TerminalController,
        cancellables: inout Set<AnyCancellable>
    ) {
        surface.$pwd.removeDuplicates().dropFirst().map { _ in () }
            .merge(with: surface.$title.removeDuplicates().dropFirst().map { _ in () })
            .sink { [weak controller] in controller?.window?.invalidateRestorableState() }
            .store(in: &cancellables)
    }

    /// The row follows its terminal's title as it changes.
    private func followTitle(
        of surface: Ghostty.SurfaceView,
        in terminals: LeoWindowTerminals,
        cancellables: inout Set<AnyCancellable>
    ) {
        let id = surface.id
        surface.$title
            .removeDuplicates()
            .sink { [weak terminals] in terminals?.retitle(id, to: $0) }
            .store(in: &cancellables)
    }

    /// B-107: `handle`'s window's surface tree is about to change (from
    /// `old` to `new`); it is reconciled once the change has landed -- on
    /// the next turn, or sooner when a content swap or its confirm comes
    /// first. Its surface leaving: the pane upstream focuses next is
    /// worked out now, while focus is still on the pane that closes
    /// (upstream moves it a turn later).
    private func surfaceTreeChanged(
        for handle: AttachmentHandle,
        from old: SplitTree<Ghostty.SurfaceView>,
        to new: SplitTree<Ghostty.SurfaceView>
    ) {
        let heir = attachments[handle].flatMap { attachment -> Ghostty.SurfaceView? in
            guard let surface = attachment.surface, !new.contains(where: { $0 === surface }),
                  let node = old.root?.node(view: surface) else { return nil }
            return old.leoFocusAfterClosing(node, focused: attachment.controller?.focusedSurface)
        }
        if let index = pendingReconciles.firstIndex(where: { $0.handle == handle }) {
            if heir != nil { pendingReconciles[index].handOn = RowHandOn(heir: heir) }
        } else {
            pendingReconciles.append(PendingReconcile(handle: handle, handOn: RowHandOn(heir: heir)))
        }
        DispatchQueue.main.async { [weak self] in self?.runPendingReconciles() }
    }

    /// Reconciles every handle whose window's tree changed, oldest first.
    /// Run on the turn after each change, and first thing in each content
    /// swap and its confirm, so a switch in the very turn a row's pane
    /// closed already finds the shell carrying its row on. Idempotent:
    /// a handle still open, or already closed, is left as it is.
    private func runPendingReconciles() {
        restoreReturnedShells()
        let pending = pendingReconciles
        pendingReconciles = []
        pending.forEach { reconcile($0.handle, handOn: $0.handOn) }
    }

    /// `handle`'s surface left what its window shows without the host
    /// hiding it or letting it go (which close its handle there and then):
    /// upstream took it out -- a split's close (File ▸ Close, ⌘W, `exit`),
    /// or an undo. A row's pane closing so hands its row on (B-082), and a
    /// plain shell is noted, so an undo putting it back restores its
    /// handle (B-108). Shown in another Leo window now -- dragged there, or
    /// an undo or redo of that -- its handle moves there instead (B-110).
    private func reconcile(_ handle: AttachmentHandle, handOn: RowHandOn) {
        guard !isOpen(handle) else { return }
        if let (surface, holder) = movedSurface(handle) { return move(handle, of: surface, to: holder, handingOnItsRow: handOn) }
        close(handle, handingOnItsRow: handOn)
    }

    /// `handle`'s surface and the other open Leo window whose tree holds
    /// it, if one does.
    private func movedSurface(_ handle: AttachmentHandle) -> (Ghostty.SurfaceView, TerminalController)? {
        guard let attachment = attachments[handle], let surface = attachment.surface,
              let holder = windowHolding(surface, besides: attachment.controller) else { return nil }
        return (surface, holder)
    }

    /// B-110: the open Leo window, other than `controller`, whose tree
    /// holds `surface`. Tree ownership -- not the view's window, which lags
    /// a move -- and `controller` is left out: a window closing on an undo
    /// still holds the surface it gave back.
    private func windowHolding(_ surface: Ghostty.SurfaceView, besides controller: TerminalController?) -> TerminalController? {
        let owner = BaseTerminalController.controller(owning: surface) as? TerminalController
        return ([owner].compactMap { $0 } + TerminalController.all).first {
            $0 !== controller && $0.leoSession != nil && $0.window != nil && !$0.leoWindowDidClose && $0.surfaceTree.contains(surface)
        }
    }

    /// B-110: `handle`'s surface is shown in `controller`'s window now, and
    /// its handle goes with it -- reported `.moved`, never `.closed`: an
    /// agent's tmux client is the same one, and nothing about the shell
    /// changed. The row it was is handed on at home (D-190), as its pane
    /// closing there would; no departure is noted, since it didn't leave
    /// Leo's windows. In its new window it is a terminal row when it is a
    /// plain shell and what that window shows holds no row and no agent
    /// (always so in a window a drag opened for it); otherwise a split
    /// beside them, as an undo-restored pane is (D-280). An exited agent's
    /// rebirth placeholder goes with it.
    private func move(
        _ handle: AttachmentHandle,
        of surface: Ghostty.SurfaceView,
        to controller: TerminalController,
        handingOnItsRow handOn: RowHandOn?
    ) {
        guard let attachment = attachments.removeValue(forKey: handle) else { return }
        if attachment.isTerminalRow { removeTerminalRow(handle, of: attachment, handingOn: handOn) }
        let isRow = !attachment.isAgent && surface.leoAgentName == nil
            && !controller.surfaceTree.contains { $0 !== surface && (isTerminalRow($0) || isAgent($0)) }
        let home = attachment.controller?.leoSession
        let isPlaceholder = home?.placeholderSurfaceIDs.contains(handle.surfaceID) == true
        if isPlaceholder { home?.fillPlaceholder(surfaceID: handle.surfaceID) }
        do {
            let moved = try register(controller, surface: surface, isAgent: attachment.isAgent, isTerminalRow: isRow)
            if isRow { selectShownTerminal(in: controller) }
            if isPlaceholder { controller.leoSession?.rebirthPlaceholder(surfaceID: handle.surfaceID) }
            continuation.yield(.moved(from: handle, to: moved))
            Self.logger.log("moved window=\(moved.windowID.rawValue.uuidString, privacy: .public) row=\(isRow)")
        } catch {
            continuation.yield(.closed(handle))
            Self.logger.log("move failed error=\(String(describing: error), privacy: .public)")
        }
        reportFocus()
    }

    /// One close hook per window, installed with its first handle.
    private func observeClose(of controller: TerminalController, as windowID: LeoWindowID) {
        guard windowCloseObservers[windowID] == nil, let window = controller.window else { return }
        windowCloseObservers[windowID] = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: window, queue: .main
        ) { [weak self] _ in MainActor.assumeIsolated { self?.windowWillClose(windowID) } }
    }

    /// Every handle the window held closes, and its hidden trees go with
    /// it: no tmux client outlives its window. Keyed by window, so nothing
    /// here depends on its (weakly held) surfaces still being alive. A
    /// surface another Leo window shows now -- the window a drag opened,
    /// closing on the move's undo -- keeps its handle there (B-110).
    private func windowWillClose(_ windowID: LeoWindowID) {
        if let observer = windowCloseObservers.removeValue(forKey: windowID) {
            NotificationCenter.default.removeObserver(observer)
        }
        for handle in attachments.keys.filter({ $0.windowID == windowID }) {
            if let (surface, holder) = movedSurface(handle) {
                move(handle, of: surface, to: holder, handingOnItsRow: nil)
            } else {
                close(handle)
            }
        }
        live.releaseAll(in: windowID)
        departed.removeAll { $0.windowID == windowID }
    }

    /// `handingOnItsRow`: `handle`'s pane closed from what its window shows,
    /// beside a split, so a plain shell left there may carry its row on
    /// (B-082), and -- a plain shell itself -- an undo may put it back
    /// (B-108); or it left a row's hidden layout (B-333), whose rest may
    /// carry its row on the same way. Every other close -- let go, its
    /// window's, or its whole content's -- leaves nothing that was beside
    /// it, and nothing an undo brings back.
    private func close(_ handle: AttachmentHandle, handingOnItsRow handOn: RowHandOn? = nil) {
        guard let attachment = attachments.removeValue(forKey: handle) else { return }
        if let handOn, handOn.layout == nil { noteDeparture(of: attachment, from: handle.windowID) }
        if attachment.isTerminalRow { removeTerminalRow(handle, of: attachment, handingOn: handOn) }
        continuation.yield(.closed(handle))
        reportFocus()
    }

    /// B-108: a plain shell Leo made left what its window shows by
    /// upstream's hand. Upstream's undo (or redo) can put the very same
    /// surface back, so it is noted -- weakly: once no undo holds it, it
    /// frees and the note with it. An agent's pane, even one only titled
    /// after an agent, is never noted (D-192).
    private func noteDeparture(of attachment: Attachment, from windowID: LeoWindowID) {
        guard !attachment.isAgent, let controller = attachment.controller,
              let surface = attachment.surface, surface.leoAgentName == nil else { return }
        departed.removeAll { $0.surface == nil || $0.surface === surface }
        departed.append(DepartedShell(controller: controller, surface: surface, windowID: windowID))
    }

    /// B-108: a noted shell back in its own window's tree -- an undo or
    /// redo of a split's close or New Split -- gets its handle again, as a
    /// plain shell beside what is shown (not a row: a row it had was
    /// carried on beside it, D-190), so a later close can hand a row to
    /// it. Only the window it left takes it back; a pane that moved to
    /// another Leo window never departed -- its handle moved with it
    /// (`move`, B-110). Run before reconciling, and before adopting, so a
    /// close in the undo's own turn already finds it.
    ///
    /// Global: any window's drain or adoption restores every window's
    /// returned shells, each checked against the controller it left. Open
    /// edge: a window holding no registered handle (reachable only through
    /// D-192's handle-less agent panes) hears no tree change, so its
    /// returned shell is restored lazily, on the next drain or adoption
    /// anywhere -- noted for B-058.
    private func restoreReturnedShells() {
        let (returned, waiting) = departed.reduce(into: ([DepartedShell](), [DepartedShell]())) { notes, shell in
            guard shell.surface != nil, shell.controller != nil else { return }
            if shell.hasReturned { notes.0.append(shell) } else { notes.1.append(shell) }
        }
        departed = waiting
        returned.forEach(restore)
    }

    private func restore(_ shell: DepartedShell) {
        guard let controller = shell.controller, let surface = shell.surface, surface.leoAgentName == nil,
              !attachments.values.contains(where: { $0.surface === surface }) else { return }
        do {
            let handle = try register(controller, surface: surface, isAgent: false)
            Self.logger.log("restoreReturnedShells window=\(handle.windowID.rawValue.uuidString, privacy: .public)")
        } catch {
            Self.logger.log("restoreReturnedShells failed error=\(String(describing: error), privacy: .public)")
        }
    }

    /// A closed shell's row goes -- or, handed on, carries on as the
    /// orphaned shell beside it (`adoptOrphanedShell`). Selected -- a
    /// hidden row arrowed onto, closed or exited -- the sidebar selects
    /// what the window shows instead: its row, or none so the agent's
    /// selection shows (B-071, D-116, D-142).
    private func removeTerminalRow(_ handle: AttachmentHandle, of attachment: Attachment, handingOn handOn: RowHandOn?) {
        guard let controller = attachment.controller ?? registry.controller(for: handle.windowID),
              let terminals = controller.leoSession?.terminals else { return }
        let wasSelected = terminals.selection == handle.surfaceID
        let isHandedOn = handOn.map {
            adoptOrphanedShell(replacing: handle, preferring: $0.heir, in: $0.layout ?? controller.surfaceTree, of: controller, terminals: terminals)
        } ?? false
        if !isHandedOn { terminals.remove(handle.surfaceID) }
        if wasSelected { selectShownTerminal(in: controller) }
    }

    /// B-082: a row's pane closed beside a split, and what its window
    /// shows now -- or, B-333, what is left of its hidden layout, `tree` --
    /// holds no row and no agent. A plain shell Leo made there
    /// -- `preferred`, the pane upstream focuses next (B-107), else the
    /// first in tree order -- carries the row on in its sidebar slot,
    /// titled by its terminal, its selection moving along: the sidebar
    /// still reaches what the window shows, selecting what has keyboard
    /// focus, and a switch hides it as any row's rather than killing it.
    /// `false` when there is none (beside an agent, whose row reaches it,
    /// nothing is invented).
    private func adoptOrphanedShell(
        replacing handle: AttachmentHandle,
        preferring preferred: Ghostty.SurfaceView?,
        in tree: SplitTree<Ghostty.SurfaceView>,
        of controller: TerminalController,
        terminals: LeoWindowTerminals
    ) -> Bool {
        restoreReturnedShells()
        guard terminals.contains(handle.surfaceID),
              let (surface, adopted) = orphanedShell(in: tree, of: controller, preferring: preferred) else { return false }
        adopted.isTerminalRow = true
        terminals.replace(handle.surfaceID, with: surface.id, title: surface.title)
        followTitle(of: surface, in: terminals, cancellables: &adopted.cancellables)
        Self.logger.log("closeTerminal window=\(handle.windowID.rawValue.uuidString, privacy: .public) handedOn=true")
        return true
    }

    /// The plain shell to carry a closed row on in `tree` -- what
    /// `controller`'s window shows, or a row's hidden layout there (B-333)
    /// -- while it holds no row and no agent: `preferred` -- the
    /// pane upstream focuses next, worked out before the close (by now
    /// `focusedSurface` may still name the closed pane) -- when it is one
    /// of them, else the first in tree order (several panes closing at
    /// once can take it too). Only shells Leo made (a registered handle --
    /// one an undo put back has its own again, B-108).
    ///
    /// `controller.window != nil` only says the controller still holds its
    /// window, not that the window is open or on screen. A window that
    /// closes closes its handles in `windowWillClose`, without handing a
    /// row on, so a closing window adopts nothing all the same.
    private func orphanedShell(
        in tree: SplitTree<Ghostty.SurfaceView>,
        of controller: TerminalController,
        preferring preferred: Ghostty.SurfaceView?
    ) -> (Ghostty.SurfaceView, Attachment)? {
        guard controller.window != nil,
              !tree.contains(where: { isTerminalRow($0) || isAgent($0) }) else { return nil }
        let shells = tree.compactMap { surface in
            attachments.values
                .first { $0.controller === controller && $0.surface === surface }
                .map { (surface, $0) }
        }
        return shells.first { $0.0 === preferred } ?? shells.first
    }
}

private enum GhosttyAttachContentHostError: Error, LocalizedError {
    case originWindowClosed, noTerminalWindow, surfaceUnavailable
    case splitSourceUnavailable, cannotOpenSplit, placeholderNotEmpty, placeholderUnavailable, attachNotShown

    var errorDescription: String? {
        switch self {
        case .originWindowClosed: "The originating terminal window is closed"
        case .noTerminalWindow: "No terminal window is available"
        case .surfaceUnavailable: "The new terminal surface is unavailable"
        case .splitSourceUnavailable: "The surface to split from is no longer available"
        case .cannotOpenSplit: "Leo could not open a new split"
        case .placeholderNotEmpty: "The window is not an empty placeholder"
        case .placeholderUnavailable: "The placeholder surface is unavailable"
        case .attachNotShown: "The agent's terminal is no longer on screen"
        }
    }
}

/// B-082/B-107: a row's pane that closed beside a split may hand its row
/// on; `heir` is the pane upstream focuses next, when known. B-333:
/// `layout` is the rest of the row's hidden layout the pane left; `nil`
/// for what its window shows.
@MainActor private struct RowHandOn {
    weak var heir: Ghostty.SurfaceView?
    var layout: SplitTree<Ghostty.SurfaceView>?
}

/// B-108: a plain shell Leo made that upstream took out of `controller`'s
/// tree, held weakly until an undo puts it back or it frees.
@MainActor private struct DepartedShell {
    weak var controller: TerminalController?
    weak var surface: Ghostty.SurfaceView?
    let windowID: LeoWindowID

    /// Back in the tree of the window it left, still open.
    var hasReturned: Bool {
        guard let controller, let surface, controller.window != nil else { return false }
        return controller.surfaceTree.contains(surface)
    }
}

/// B-107: a handle to reconcile once its window's tree change lands.
@MainActor private struct PendingReconcile {
    let handle: AttachmentHandle
    var handOn: RowHandOn
}

@MainActor private final class Attachment {
    weak var controller: TerminalController?
    weak var surface: Ghostty.SurfaceView?
    /// An agent attach (a tmux client), not a plain shell.
    let isAgent: Bool
    /// A terminal row's own shell (B-057) -- or, since its row's pane
    /// closed beside it, the one carrying that row on (B-082).
    var isTerminalRow: Bool
    var cancellables: Set<AnyCancellable> = []

    init(controller: TerminalController, surface: Ghostty.SurfaceView, isAgent: Bool, isTerminalRow: Bool) {
        self.controller = controller
        self.surface = surface
        self.isAgent = isAgent
        self.isTerminalRow = isTerminalRow
    }
}
