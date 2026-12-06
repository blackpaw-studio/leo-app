import AppKit
import LeoKit
import SwiftUI

/// Bridges an `NSSplitViewController` into SwiftUI so the agents sidebar has
/// a genuine `NSSplitView` divider: authoritative resize callbacks instead
/// of `NSApp.currentEvent` sniffing, true pane collapse instead of a
/// hidden/zero-width view, and a real accessibility splitter (VoiceOver can
/// adjust it out of the box, no custom `accessibilityAdjustableAction`
/// needed).
///
/// Window resizes are kept from disturbing the sidebar's width by giving it
/// a higher holding priority than the detail (terminal) pane: `NSSplitView`
/// resizes the lower-priority pane first, so the terminal absorbs window
/// resizes until it reaches its minimum width. Past that the sidebar gives
/// way, so only a divider move is persisted (see
/// `LeoSplitViewController.splitViewDidResizeSubviews`).
///
/// Both priorities live in `NSSplitView`'s low band (see
/// `LeoSidebarSplitMetrics`). Only their *order* matters for who absorbs a
/// window resize, and raising them out of that band freezes the pane.
struct LeoSplitViewRepresentable<Sidebar: View, Detail: View>: NSViewControllerRepresentable {
    var isSidebarVisible: Bool
    /// The width to apply when the split view is created, and again when the
    /// sidebar transitions from hidden to shown. NOT reapplied on every
    /// SwiftUI body evaluation -- once the sidebar is visible, the live
    /// `NSSplitView` owns its own width and a user drag is the only thing
    /// that should move it. Re-consulting this on every update (as a
    /// `GeometryReader`-derived value previously did) is what caused the
    /// divider to snap back to a stale value mid-drag.
    var preferredWidth: CGFloat
    var onDividerWidthChange: (CGFloat) -> Void
    let sidebar: Sidebar
    let detail: Detail
    /// The window's editor pane, a trailing item that collapses while no
    /// file is open (B-004).
    var editor: LeoEditorTabs?
    /// The window's workspace browser, an item on the editor's leading
    /// edge that collapses while it's closed (B-005).
    var browser: LeoWorkspaceBrowserModel?
    /// The toolbar height the side panes' header rows start below, plus
    /// the chrome's gap (they follow it as it changes); nil keeps their
    /// own rows.
    var sidePaneHeaderTopInset: LeoToolbarInset?
    /// The window's rows' panes (B-274): the editor and browser items show
    /// the pane of the row on screen. Takes the place of `editor` and
    /// `browser`.
    var panes: LeoRowPanes?
    var onPaneContainer: (LeoRowPaneContainerViewController) -> Void = { _ in }
    /// Where Browser and Files dock (B-439), app-wide; nil keeps a split of
    /// its own, everything on the right.
    var paneDock: LeoPaneDockStore?
    /// The agent pane under the detail column (plugins' summaries and bodies), and
    /// the agent the window shows; nil without a plugin system.
    var agentPane: LeoAgentPaneModel?
    var agentPaneAgent: LeoAgentPaneAgent?
    /// The IDE layout (1a/1b) Files on an agent row puts the column in, app-wide.
    var ideLayout: LeoIDELayoutStore?
    /// The split view is in a window and has laid out once: the window's
    /// toolbar can bind its tracking separator to it. Called once.
    var onSplitViewReady: (NSSplitView) -> Void = { _ in }
    /// The sidebar collapsed, or stayed collapsed, to keep the terminal at
    /// its floor (D-036, D-058).
    var onSidebarAutoCollapse: () -> Void = {}
    /// The sidebar the floor collapsed came back (D-059).
    var onSidebarAutoRestore: () -> Void = {}

    func makeCoordinator() -> Coordinator {
        Coordinator()
    }

    func makeNSViewController(context: Context) -> LeoSplitViewController {
        let components = LeoSplitViewControllerFactory.make(
            isSidebarVisible: isSidebarVisible,
            preferredWidth: preferredWidth,
            onDividerWidthChange: onDividerWidthChange,
            sidebar: AnyView(sidebar),
            detail: AnyView(detail),
            editor: editor,
            browser: browser,
            panes: panes,
            paneDock: paneDock,
            agentPane: agentPane,
            ideLayout: ideLayout,
            sidePaneHeaderTopInset: sidePaneHeaderTopInset,
            onSidebarAutoCollapse: onSidebarAutoCollapse,
            onSidebarAutoRestore: onSidebarAutoRestore)

        components.controller.onSplitViewReady = onSplitViewReady
        context.coordinator.sidebarHosting = components.sidebarHosting
        context.coordinator.detailHosting = components.detailHosting
        components.controller.paneDock?.containers.forEach(onPaneContainer)

        return components.controller
    }

    func updateNSViewController(_ controller: LeoSplitViewController, context: Context) {
        controller.onDividerWidthChange = onDividerWidthChange
        controller.onSidebarAutoCollapse = onSidebarAutoCollapse
        controller.onSidebarAutoRestore = onSidebarAutoRestore
        controller.onSplitViewReady = onSplitViewReady
        context.coordinator.sidebarHosting?.rootView = AnyView(sidebar)
        context.coordinator.detailHosting?.rootView = AnyView(detail)
        // Opening the pane's plugin slots mutates published state, which must not happen
        // inside a SwiftUI update: defer it (the last agent wins).
        context.coordinator.scheduleAgent(agentPaneAgent, on: agentPane)

        guard let sidebarItem = controller.sidebarItem else { return }

        // Only reconcile the visible/collapsed state here -- an already
        // visible sidebar's width is left entirely alone (see
        // `preferredWidth` doc comment above). `lastKnownVisible` is how we
        // tell "the sidebar just went from hidden to shown, apply the stored
        // width" apart from "the sidebar is already shown and the user is
        // dragging it, leave it alone".
        let isShowing = isSidebarVisible && !controller.lastKnownVisible
        if isShowing, sidebarItem.isCollapsed, controller.sidebarSqueezesTerminal(atWidth: preferredWidth) {
            // D-058: stays collapsed, as if it had made room; the session
            // hears so after this update (not during it).
            let onSidebarAutoCollapse = onSidebarAutoCollapse
            DispatchQueue.main.async { onSidebarAutoCollapse() }
            return
        }
        controller.lastKnownVisible = isSidebarVisible

        guard sidebarItem.isCollapsed == isSidebarVisible else { return }
        // The user's call from here on: not the floor's to undo.
        controller.forgetFloorCollapse()

        // `isCollapsed` flips immediately while the pane's frame animates
        // over several frames. Every intermediate `splitViewDidResizeSubviews`
        // would otherwise look like a genuine user drag and persist a
        // mid-animation width, corrupting the stored preference. Suppress
        // persistence until the animation finishes.
        controller.isApplyingProgrammaticWidth = true
        let widthToApplyOnShow = preferredWidth
        NSAnimationContext.runAnimationGroup { _ in
            sidebarItem.animator().isCollapsed = !isSidebarVisible
        } completionHandler: {
            if isShowing {
                // Restore the stored width now that the pane is back in the
                // view tree; `applyProgrammaticWidth` takes over clearing
                // `isApplyingProgrammaticWidth` for us.
                controller.applyProgrammaticWidth(widthToApplyOnShow)
            } else {
                DispatchQueue.main.async {
                    controller.isApplyingProgrammaticWidth = false
                }
            }
        }
    }

    /// Holds the `NSHostingController`s so their `rootView` can be updated
    /// in place across SwiftUI body re-evaluations without recreating the
    /// AppKit view hierarchy.
    @MainActor final class Coordinator: NSObject {
        var sidebarHosting: NSHostingController<AnyView>?
        var detailHosting: NSHostingController<AnyView>?
        /// The agent the next main-queue turn hands to the pane model. Several
        /// updates in one turn collapse to a single hand-off of the latest.
        private var pendingAgent: LeoAgentPaneAgent??

        func scheduleAgent(_ agent: LeoAgentPaneAgent?, on pane: LeoAgentPaneModel?) {
            guard let pane else { return }
            let isScheduled = pendingAgent != nil
            pendingAgent = .some(agent)
            guard !isScheduled else { return }
            DispatchQueue.main.async { [weak self, weak pane] in
                guard let self, let latest = self.pendingAgent else { return }
                self.pendingAgent = nil
                pane?.setAgent(latest)
            }
        }
    }
}

@MainActor
enum LeoSplitViewControllerFactory {
    static func make(
        isSidebarVisible: Bool,
        preferredWidth: CGFloat,
        onDividerWidthChange: @escaping (CGFloat) -> Void,
        sidebar: AnyView,
        detail: AnyView,
        editor: LeoEditorTabs? = nil,
        browser: LeoWorkspaceBrowserModel? = nil,
        panes: LeoRowPanes? = nil,
        paneDock: LeoPaneDockStore? = nil,
        agentPane: LeoAgentPaneModel? = nil,
        ideLayout: LeoIDELayoutStore? = nil,
        sidePaneHeaderTopInset: LeoToolbarInset? = nil,
        onSidebarAutoCollapse: @escaping () -> Void = {},
        onSidebarAutoRestore: @escaping () -> Void = {}
    ) -> (controller: LeoSplitViewController, sidebarHosting: NSHostingController<AnyView>, detailHosting: NSHostingController<AnyView>) {
        let controller = LeoSplitViewController()

        let sidebarHosting = NSHostingController(rootView: sidebar)
        sidebarHosting.view.setAccessibilityLabel("Agents sidebar")
        let sidebarItem = NSSplitViewItem(sidebarWithViewController: sidebarHosting)
        sidebarItem.canCollapse = true
        sidebarItem.holdingPriority = LeoSidebarSplitMetrics.sidebarHoldingPriority
        sidebarItem.minimumThickness = LeoSidebarSplitMetrics.minimumWidth
        sidebarItem.maximumThickness = LeoSidebarSplitMetrics.maximumWidth
        sidebarItem.isCollapsed = !isSidebarVisible

        let detailHosting = NSHostingController(rootView: detail)
        let sidePanes = LeoSidePanes(editor: editor, browser: browser, panes: panes)
        // The side panes dock right (the split's trailing items) or below the
        // terminal (B-439): the terminal sits over the bottom dock.
        let dock = sidePanes.panes.map {
            LeoPaneDockController(
                store: paneDock ?? LeoPaneDockStore(defaults: nil), panes: $0, terminal: detailHosting,
                hasOutline: sidePanes.hasBrowser, hasStrip: sidePanes.hasEditor, headerTopInset: sidePaneHeaderTopInset)
        }
        let terminalColumn: NSViewController = dock?.terminalDock ?? detailHosting
        // With a plugin system the detail column is the terminal over the agent pane;
        // with Files too, it puts the row in the IDE layouts (step 13b).
        let ide: LeoIDEHosting? = {
            guard let dock, let panes = sidePanes.panes, let ideLayout, let agentPane else { return nil }
            return LeoIDEHosting(
                dock: dock, placements: LeoIDEPlacementFeed.placements(panes: panes, layout: ideLayout, agentPane: agentPane),
                toolbarInset: sidePaneHeaderTopInset)
        }()
        let detailController: NSViewController = agentPane.map { model in
            let column = LeoDetailColumnController(detail: terminalColumn, model: model, ide: ide)
            // The IDE layouts put Files' outline beside the column, at its full height.
            guard ide != nil, let outline = dock?.ideOutline else { return column }
            return LeoDetailFrameController(column: column, outline: outline)
        } ?? terminalColumn
        let detailItem = NSSplitViewItem(viewController: detailController)
        detailItem.holdingPriority = LeoSidebarSplitMetrics.detailHoldingPriority
        detailItem.minimumThickness = LeoSidebarSplitMetrics.minimumTerminalWidth

        controller.addSplitViewItem(sidebarItem)
        controller.addSplitViewItem(detailItem)
        for slot in dock?.rightSlots ?? [] {
            controller.addSplitViewItem(LeoSplitViewControllerFactory.rightItem(for: slot))
        }
        controller.paneDock = dock
        controller.updateRightDockMinimum()
        controller.splitView.dividerStyle = .thin
        controller.sidebarItem = sidebarItem
        controller.detailItem = detailItem
        controller.lastKnownVisible = isSidebarVisible
        controller.onDividerWidthChange = onDividerWidthChange
        controller.onSidebarAutoCollapse = onSidebarAutoCollapse
        controller.onSidebarAutoRestore = onSidebarAutoRestore
        controller.applyProgrammaticWidth(preferredWidth)

        return (controller, sidebarHosting, detailHosting)
    }

    /// A right-edge slot's item: Files' outline or the tab strip. Each
    /// collapses while it has nothing to show; a drag stops at its minimum
    /// (B-439) rather than closing it.
    private static func rightItem(for slot: LeoDockSlotViewController) -> NSSplitViewItem {
        let item = NSSplitViewItem(viewController: slot)
        item.canCollapse = false
        item.isCollapsed = !slot.isPaneOpen
        switch slot.column {
        case .outline:
            item.holdingPriority = LeoSidebarSplitMetrics.browserHoldingPriority
            item.minimumThickness = LeoWorkspaceBrowserViewController.minimumWidth
        case .strip:
            item.holdingPriority = LeoSidebarSplitMetrics.editorHoldingPriority
            item.minimumThickness = LeoEditorPaneViewController.minimumWidth
        }
        return item
    }
}

/// `NSSplitViewController` subclass that persists the sidebar's width when
/// the user moves the sidebar divider, via the inherited
/// `NSSplitViewDelegate` conformance rather than a separate notification
/// observer.
///
/// Width clamping is handled entirely by the split view items'
/// `minimumThickness`/`maximumThickness`. It deliberately does NOT implement
/// the legacy sizing delegate methods (`constrainMinCoordinate`,
/// `constrainMaxCoordinate`, `splitView(_:resizeSubviewsWithOldSize:)`):
/// implementing any of those opts the split view out of constraint-based
/// layout, which `NSSplitViewController` requires, and AppKit then throws
/// `NSInternalInconsistencyException` from `viewDidLoad` -- taking the whole
/// app down at launch.
final class LeoSplitViewController: NSSplitViewController {
    var sidebarItem: NSSplitViewItem?
    /// The terminal's item.
    var detailItem: NSSplitViewItem?
    /// The terminal over the agent pane, inside the IDE frame when Files is there.
    var detailColumn: LeoDetailColumnController? {
        let detail = detailItem?.viewController
        return (detail as? LeoDetailFrameController)?.column ?? detail as? LeoDetailColumnController
    }
    /// The window's docks (B-439); nil without side panes.
    var paneDock: LeoPaneDockController?
    var onDividerWidthChange: ((CGFloat) -> Void)?
    /// Handed the split view the first time it lays out inside a window;
    /// see `LeoSplitViewRepresentable.onSplitViewReady`.
    var onSplitViewReady: ((NSSplitView) -> Void)?
    private var hasHandedOverSplitView = false
    /// The sidebar was collapsed to keep the terminal at its floor; the
    /// window's session records it as hidden (not persisted).
    var onSidebarAutoCollapse: () -> Void = {}
    /// The sidebar the floor collapsed came back as the window widened
    /// (D-059); the window's session records it as shown (not persisted).
    var onSidebarAutoRestore: () -> Void = {}
    var isApplyingProgrammaticWidth = false
    var lastPersistedWidth: CGFloat = 0
    /// Tracks the sidebar's visibility as of the last `updateNSViewController`
    /// call, so a hidden-to-shown transition (which should restore the
    /// stored width) can be told apart from "already shown, leave the width
    /// the user is dragging alone".
    var lastKnownVisible = false
    /// A width requested before the split view could honour it, applied once
    /// the view reaches a window and lays out. See `applyProgrammaticWidth`.
    private var pendingWidth: CGFloat?
    /// A pane shown before the split view could lay it out, widened to its
    /// opening width once it can. See `openAtHalfWidth`.
    private var pendingOpening: NSSplitViewItem?
    /// Applies a width we chose ourselves -- at controller creation, or when
    /// the sidebar transitions from hidden to shown -- as opposed to one the
    /// user just dragged to. `isApplyingProgrammaticWidth` suppresses
    /// `splitViewDidResizeSubviews` from re-persisting this as if it were
    /// user intent.
    ///
    /// The flag stays set until the next main-queue turn, covering both any
    /// resize callback `setPosition` delivers now and the layout settled on
    /// that later turn. Clearing it synchronously would let a deferred
    /// programmatic resize get persisted as if the user had dragged there.
    /// A width that has to wait for the split view is held in `pendingWidth`;
    /// this path doesn't raise the flag, and `pendingWidth != nil` is what
    /// keeps the layouts before it's applied from being persisted.
    ///
    /// On that same turn, `lastPersistedWidth` becomes the width the
    /// sidebar actually got (B-089): a window too narrow for `width`
    /// clamps it, and recording the width asked for would make widening
    /// the window afterwards look like a drag to the clamped width.
    ///
    /// A collapsed sidebar gets no width (B-090): `setPosition` would
    /// un-collapse it. A width held in `pendingWidth` for a sidebar hidden
    /// at launch is dropped once `viewDidLayout` hands it back here, and
    /// nothing is recorded. The sidebar gets its width when it's shown:
    /// `updateNSViewController` applies the session's `preferredWidth`
    /// after un-collapsing it, and the terminal floor's restore applies
    /// the width it collapsed at.
    func applyProgrammaticWidth(_ width: CGFloat) {
        guard isReadyToPositionDivider else {
            // The split view has no width of its own yet -- it isn't in a
            // window, or hasn't laid out -- and `setPosition` against a
            // zero-width split view is silently dropped. That is what used to
            // make the sidebar open at `minimumWidth` no matter which width
            // had been stored. Hold the width and apply it from
            // `viewDidLayout`, and deliberately do NOT touch
            // `lastPersistedWidth`: recording a width that was never applied
            // would let the next resize notification overwrite the stored
            // preference with the minimum. This path doesn't raise the
            // flag; until the width is applied (B-084), `pendingWidth != nil`
            // is what keeps `splitViewDidResizeSubviews` from persisting:
            // the layouts before that report the pre-restore width, not a
            // drag.
            pendingWidth = width
            return
        }

        if sidebarItem?.isCollapsed == true {
            // A collapsed sidebar has no width to place, and `setPosition`
            // would un-collapse it -- a sidebar hidden at launch then showed
            // for a layout and re-collapsed with an animation (B-090). It
            // gets the stored width when it's shown.
            clearProgrammaticWidthFlagSoon()
            return
        }

        isApplyingProgrammaticWidth = true
        splitView.setPosition(width, ofDividerAt: 0)
        lastPersistedWidth = width
        clearProgrammaticWidthFlagSoon(recordingAppliedWidth: true)
    }

    /// Gives a shown sidebar `width` again after an explicit window reset
    /// (Return To Default Size, D-361), even where the launch clamped it:
    /// a passive widen keeps a launch clamp (D-237). Lays out first, so
    /// the sidebar's maximum already follows a window resized this same
    /// turn when `setPosition` runs, rather than relying on AppKit to
    /// settle the split before it positions the divider. Goes
    /// through `applyProgrammaticWidth`, so nothing is persisted (D-233)
    /// and it lands before the window draws (D-145). Not inside a layout
    /// pass. A hidden or floor-collapsed sidebar is left alone, and
    /// beside a side pane it grows only as far as the terminal keeps its
    /// floor (D-058).
    func restoreSidebarWidth(_ width: CGFloat) {
        guard isReadyToPositionDivider, let sidebarItem, !sidebarItem.isCollapsed else { return }
        view.layoutSubtreeIfNeeded()
        applyProgrammaticWidth(min(width, widestSidebarKeepingTerminalFloor(sidebarItem)))
    }

    /// Beside a shown side pane, the sidebar's current width plus the room
    /// the terminal has above its floor: `setPosition` on the sidebar's
    /// divider takes only from the terminal, whose own minimum is far
    /// under the floor. Without a side pane there's no floor to keep.
    private func widestSidebarKeepingTerminalFloor(_ sidebarItem: NSSplitViewItem) -> CGFloat {
        guard let detailItem, sidePaneItems.contains(where: { !$0.isCollapsed }) else { return .greatestFiniteMagnitude }
        let room = detailItem.viewController.view.frame.width - LeoSidebarSplitMetrics.terminalFloor
        return sidebarWidth(of: sidebarItem) + max(0, room)
    }

    /// Before `item` (the browser or the editor) is shown: if the terminal
    /// would end up under `LeoSidebarSplitMetrics.terminalFloor`, collapses
    /// the agents sidebar first (D-036). If that still isn't enough, the
    /// pane opens anyway -- the user's action is never refused. Does
    /// nothing before the split view is in a window and has a width.
    func makeRoom(forShowing item: NSSplitViewItem) {
        guard isReadyToPositionDivider, let sidebarItem, !sidebarItem.isCollapsed else { return }
        let paneWidths = splitViewItems.filter { ($0 !== detailItem && !$0.isCollapsed) || $0 === item }.map { pane in
            // Pane widths (the sidebar's view sits inset inside its pane on macOS 26).
            let width = Self.paneWidth(of: pane.viewController.view, in: splitView)
            return pane === item ? max(pane.minimumThickness, width) : width
        }
        guard squeezesTerminal(paneWidths) else { return }
        autoCollapseSidebar()
    }

    /// Whether showing the sidebar `width` wide (⌘⇧L) would take the
    /// terminal under its floor beside a side pane (D-058): it then stays
    /// collapsed, as if it had collapsed to make room. Without a side
    /// pane, or before the split view is in a window, it never does.
    func sidebarSqueezesTerminal(atWidth width: CGFloat) -> Bool {
        let sidePanes = sidePaneItems.filter { !$0.isCollapsed }
        guard isReadyToPositionDivider, let sidebarItem, !sidePanes.isEmpty else { return false }
        let sidebarWidth = min(max(width, sidebarItem.minimumThickness + sidebarInset), sidebarItem.maximumThickness + sidebarInset)
        return squeezesTerminal([sidebarWidth] + sidePanes.map { $0.viewController.view.frame.width })
    }

    private var sidePaneItems: [NSSplitViewItem] {
        splitViewItems.filter { $0 !== sidebarItem && $0 !== detailItem }
    }

    private func squeezesTerminal(_ paneWidths: [CGFloat]) -> Bool {
        LeoSidebarSplitMetrics.squeezesTerminal(
            splitWidth: splitView.bounds.width, paneWidths: paneWidths, dividerThickness: splitView.dividerThickness)
    }

    /// Collapses the sidebar for the terminal floor; the window's session
    /// records it as hidden. It's transient (D-059): remembered, with its
    /// width, to come back as the window widens.
    private func autoCollapseSidebar() {
        guard let sidebarItem else { return }
        floorCollapsedSidebarWidth = sidebarWidth(of: sidebarItem)
        sidebarItem.isCollapsed = true
        lastKnownVisible = false
        onSidebarAutoCollapse()
    }

    /// The width of the sidebar the floor collapsed, to restore it at.
    private var floorCollapsedSidebarWidth: CGFloat?
    /// The side pane the floor squeezed, and its width before.
    private var squeezedPane: (item: NSSplitViewItem, width: CGFloat)?

    /// The sidebar's width when IDE layout 1b collapsed it (step 13b), to
    /// restore on leaving 1b; see `LeoSplitViewController+IDE`.
    var ideCollapsedSidebarWidth: CGFloat?

    /// The user showed or hid the sidebar: a collapse the floor (or IDE
    /// layout 1b) made is no longer theirs to undo.
    func forgetFloorCollapse() {
        floorCollapsedSidebarWidth = nil
        ideCollapsedSidebarWidth = nil
    }

    private func restoreSidebar() {
        guard let sidebarItem, let width = floorCollapsedSidebarWidth else { return }
        floorCollapsedSidebarWidth = nil
        isApplyingProgrammaticWidth = true
        sidebarItem.isCollapsed = false
        lastKnownVisible = true
        applyProgrammaticWidth(width)
        onSidebarAutoRestore()
    }

    /// How far the pane the floor squeezed is under its earlier width;
    /// forgotten once it's back, or closed.
    private func squeezedPaneRegrowth() -> CGFloat {
        guard let squeezed = squeezedPane, !squeezed.item.isCollapsed else {
            squeezedPane = nil
            return 0
        }
        let regrowth = squeezed.width - squeezed.item.viewController.view.frame.width
        if regrowth <= 0.5 { squeezedPane = nil }
        return max(0, regrowth)
    }

    /// The shown side pane a move of the terminal's trailing divider
    /// resizes: the one with the lowest holding priority (the editor).
    private var absorbingPane: NSSplitViewItem? {
        sidePaneItems.filter { !$0.isCollapsed }.min { $0.holdingPriority < $1.holdingPriority }
    }

    /// The split's width at the last layout, to tell a narrowing window
    /// from a divider drag.
    private var lastSplitWidth: CGFloat?
    /// The absorbing pane and its width before this layout: a jump (zoom,
    /// tiling) squeezes it within the resize's own layout, before the
    /// floor acts, so its earlier width is only known from here.
    private var paneBeforeLayout: (item: NSSplitViewItem, width: CGFloat)?

    /// Keeps the terminal floor as the window resizes (D-058): see
    /// `LeoSidebarSplitMetrics.floorStep`. The split's width change is
    /// taken now; the step is decided and applied after this layout pass
    /// (the split's items can't change mid-layout, and the panes' frames
    /// are only final then).
    private func keepTerminalFloor() {
        guard isReadyToPositionDivider else { return }
        let splitWidth = splitView.bounds.width
        let change = lastSplitWidth.map { splitWidth - $0 } ?? 0
        lastSplitWidth = splitWidth
        guard abs(change) > 0.5 else { return }
        let paneBefore = change < 0 ? paneBeforeLayout : nil
        DispatchQueue.main.async { [weak self] in
            self?.applyFloorStep(splitWidthChange: change, paneBefore: paneBefore)
        }
    }

    /// The window narrowed and the split itself took from the absorbing
    /// pane, `before` as it was: a squeeze to undo on widening (B-037).
    private func rememberSqueeze(from before: (item: NSSplitViewItem, width: CGFloat)?) {
        guard squeezedPane == nil, let before, !before.item.isCollapsed,
              before.item.viewController.view.frame.width < before.width - 0.5 else { return }
        squeezedPane = before
    }

    /// `paneBefore`: the absorbing pane before a narrowing, which the
    /// split may already have squeezed. `isFollowUp`: the step before this
    /// one, in the same resize, moved something itself -- no later layout
    /// asks again, so this asks once.
    private func applyFloorStep(
        splitWidthChange: CGFloat, paneBefore: (item: NSSplitViewItem, width: CGFloat)? = nil, isFollowUp: Bool = false
    ) {
        guard isReadyToPositionDivider, let sidebarItem, let detailItem else { return }
        view.layoutSubtreeIfNeeded()
        rememberSqueeze(from: paneBefore)
        let step = LeoSidebarSplitMetrics.floorStep(LeoSidebarSplitMetrics.FloorState(
            terminalWidth: detailItem.viewController.view.frame.width, splitWidthChange: splitWidthChange,
            isSidebarShown: !sidebarItem.isCollapsed, isSidePaneShown: sidePaneItems.contains { !$0.isCollapsed },
            paneRegrowth: squeezedPaneRegrowth(),
            restorableSidebarWidth: sidebarItem.isCollapsed ? floorCollapsedSidebarWidth.map { $0 + splitView.dividerThickness } : nil))
        switch step {
        case .none: break
        case .collapseSidebar:
            autoCollapseSidebar()
            // Not a resize, so no later layout asks again: whatever the
            // sidebar didn't free, the side panes give now.
            if !isFollowUp { applyFloorStep(splitWidthChange: splitWidthChange, isFollowUp: true) }
        case let .widenTerminal(deficit): widenTerminal(by: deficit)
        case let .growPane(amount):
            moveTerminalTrailingDivider(by: -amount)
            // A jump wide enough for the pane and the sidebar: the sidebar
            // the floor collapsed comes back too (B-037).
            if !isFollowUp { applyFloorStep(splitWidthChange: splitWidthChange, isFollowUp: true) }
        case .restoreSidebar: restoreSidebar()
        }
    }

    /// Moves the terminal's trailing divider `deficit` over, at most what
    /// the side panes have above their minimums: the holding priorities
    /// then take it from the editor first, then the browser. A divider
    /// move (unlike changing priorities) also resets the panes' preferred
    /// widths, so widening the window again goes to the terminal -- after
    /// the squeezed pane (remembered here) grows back.
    private func widenTerminal(by deficit: CGFloat) {
        let slack = sidePaneItems.filter { !$0.isCollapsed }.reduce(0) { total, pane in
            total + max(0, pane.viewController.view.frame.width - pane.minimumThickness)
        }
        let move = min(deficit, slack)
        guard move > 0.5 else { return }
        if squeezedPane == nil, let pane = absorbingPane {
            squeezedPane = (pane, pane.viewController.view.frame.width)
        }
        moveTerminalTrailingDivider(by: move)
    }

    /// Positive widens the terminal, negative gives the side panes more.
    private func moveTerminalTrailingDivider(by offset: CGFloat) {
        let panes = splitView.arrangedSubviews
        guard let detailItem, panes.count == splitViewItems.count,
              let terminalIndex = splitViewItems.firstIndex(of: detailItem), terminalIndex < panes.count - 1 else { return }
        isApplyingDockWidth = true
        splitView.setPosition(panes[terminalIndex].frame.maxX + offset, ofDividerAt: terminalIndex)
        DispatchQueue.main.async { [weak self] in self?.isApplyingDockWidth = false }
    }

    /// After `item` (the editor) is shown: widens it to half of what it
    /// shares with the terminal (`LeoSidebarSplitMetrics.openingPaneWidth`,
    /// D-038) once the un-collapse has laid out, as the sidebar gets its
    /// stored width back after it's shown. Before the split view is in a
    /// window and has a width, that waits for its first layout.
    ///
    /// Only the terminal's trailing divider moves: the holding priorities
    /// then keep a shown browser's width and give the editor what the
    /// terminal gives up, collapsed browser or not; the sidebar isn't
    /// touched.
    ///
    /// The right dock's strip opens at the width the user last dragged it
    /// to instead, once there is one (B-439), still keeping the terminal
    /// its floor.
    func openAtHalfWidth(_ item: NSSplitViewItem) {
        guard isReadyToPositionDivider else {
            pendingOpening = item
            return
        }
        view.layoutSubtreeIfNeeded()
        // The split's own subviews: an item's view may sit in a wrapper.
        let panes = splitView.arrangedSubviews
        guard !item.isCollapsed, let detailItem, panes.count == splitViewItems.count,
              let terminalIndex = splitViewItems.firstIndex(of: detailItem), let index = splitViewItems.firstIndex(of: item) else { return }
        let width = panes[index].frame.width
        let terminal = panes[terminalIndex].frame
        let remembered = item.viewController === paneDock?.rightStrip ? paneDock?.store.size(of: .right) : nil
        let opening = remembered.map {
            LeoPaneDockMetrics.clampedSize(
                max($0, item.minimumThickness), available: width + terminal.width, terminalFloor: LeoSidebarSplitMetrics.terminalFloor)
        } ?? LeoSidebarSplitMetrics.openingPaneWidth(sharedWidth: width + terminal.width, minimum: item.minimumThickness)
        guard remembered == nil ? opening > width + 0.5 : abs(opening - width) > 0.5 else { return }
        isApplyingDockWidth = true
        splitView.setPosition(terminal.maxX - (opening - width), ofDividerAt: terminalIndex)
        DispatchQueue.main.async { [weak self] in self?.isApplyingDockWidth = false }
    }

    /// The right dock stops at `LeoPaneDockMetrics.minimumSize` as a whole
    /// (B-439). Its strip's item has that minimum; Files' outline alone on
    /// the right (no file open) is the whole dock, so it takes the dock's
    /// minimum then and its own beside the strip. Run after a right item
    /// shows or hides.
    func updateRightDockMinimum() {
        guard let paneDock, let outline = paneDock.rightOutline.flatMap(splitViewItem(for:)) else { return }
        let isStripShown = paneDock.rightStrip.flatMap(splitViewItem(for:)).map { !$0.isCollapsed } ?? false
        let minimum = isStripShown
            ? LeoWorkspaceBrowserViewController.minimumWidth
            : max(LeoWorkspaceBrowserViewController.minimumWidth, LeoPaneDockMetrics.minimumSize)
        if abs(outline.minimumThickness - minimum) > 0.5 { outline.minimumThickness = minimum }
    }

    /// A move of the terminal's trailing divider we make ourselves (an
    /// opening, the floor), not the user's: it sets no dock width.
    private var isApplyingDockWidth = false

    /// Remembers the right dock's width -- its strip's -- when the user
    /// moves a divider beside it (B-439). Not the sidebar's divider, not
    /// our own moves, and not a window resize.
    private func persistDockWidth(_ userInfo: [AnyHashable: Any]?) {
        guard let userInfo, userInfo[ResizeInfoKey.userResize] != nil,
              let divider = userInfo[ResizeInfoKey.dividerIndex] as? Int, divider >= 1,
              !isApplyingDockWidth, !isApplyingProgrammaticWidth, isReadyToPositionDivider, !view.inLiveResize,
              let paneDock, let strip = paneDock.rightStrip, let item = splitViewItem(for: strip), !item.isCollapsed,
              lastSplitWidth.map({ abs($0 - splitView.bounds.width) <= 0.5 }) ?? false else { return }
        let width = Self.paneWidth(of: strip.view, in: splitView)
        guard width >= LeoPaneDockMetrics.minimumSize - 0.5, abs(width - (paneDock.store.size(of: .right) ?? -1)) > 0.5 else { return }
        paneDock.store.setSize(width, of: .right)
    }

    override func viewWillLayout() {
        super.viewWillLayout()
        paneBeforeLayout = absorbingPane.map { ($0, $0.viewController.view.frame.width) }
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        // Before a pending width is applied, so it's clamped from the
        // first layout in a window: no jump at launch (D-145).
        updateSidebarMaximum()
        if let item = pendingOpening, isReadyToPositionDivider {
            // Outside this layout pass.
            pendingOpening = nil
            DispatchQueue.main.async { [weak self] in self?.openAtHalfWidth(item) }
        }
        keepTerminalFloor()
        handOverSplitViewOnce()
        guard let width = pendingWidth, isReadyToPositionDivider else { return }
        pendingWidth = nil
        applyProgrammaticWidth(width)
    }

    /// Hands the split view to the window's toolbar the first time it lays
    /// out inside a window, outside this layout pass: the toolbar changes
    /// the window's content layout.
    private func handOverSplitViewOnce() {
        guard !hasHandedOverSplitView, view.window != nil, let handOver = onSplitViewReady else { return }
        hasHandedOverSplitView = true
        let splitView = splitView
        DispatchQueue.main.async { handOver(splitView) }
    }

    /// Ties the sidebar's maximum to the split's width (B-091), so a wide
    /// sidebar -- dragged, restored, or kept as the window narrows --
    /// leaves the content `LeoSidebarSplitMetrics.contentMinimumWidth`.
    /// A window resize that lowers it clamps the sidebar without a divider
    /// move, so nothing is persisted (D-233); widening again gives the
    /// width back (`narrowingTheWindowNarrowsAWideSidebarBeforeTheContent`).
    /// Setting it asks for another layout before the window draws, so the
    /// clamp never shows; an unchanged maximum isn't set, so that settles.
    /// How far the sidebar's view sits inside its pane (8 pt on macOS 26,
    /// 0 on 27). Item thickness limits clamp the view, the divider and the
    /// content minimum are about the pane, so limits convert through this.
    /// Kept from the last layout that had both, so a collapsed sidebar
    /// (stale frame) doesn't zero it.
    private var sidebarInset = CGFloat(0)

    private func refreshSidebarInset() {
        guard let sidebarItem, !sidebarItem.isCollapsed else { return }
        let view = sidebarItem.viewController.view
        let pane = Self.paneWidth(of: view, in: splitView)
        guard pane > 0, view.frame.width > 0 else { return }
        sidebarInset = max(0, pane - view.frame.width)
    }

    private func updateSidebarMaximum() {
        guard let sidebarItem, splitView.bounds.width > 0 else { return }
        refreshSidebarInset()
        let maximum = LeoSidebarSplitMetrics.itemThickness(
            forPaneWidth: LeoSidebarSplitMetrics.sidebarMaximumWidth(
                splitWidth: splitView.bounds.width, dividerThickness: splitView.dividerThickness),
            inset: sidebarInset)
        let minimum = LeoSidebarSplitMetrics.itemThickness(
            forPaneWidth: LeoSidebarSplitMetrics.minimumWidth, inset: sidebarInset)
        if abs(sidebarItem.minimumThickness - minimum) > 0.5 { sidebarItem.minimumThickness = minimum }
        guard abs(sidebarItem.maximumThickness - maximum) > 0.5 else { return }
        sidebarItem.maximumThickness = maximum
    }

    /// The sidebar's width as the divider sets it: its pane's, not its
    /// view's. On macOS 26 the sidebar's view sits inside the pane with an
    /// 8 pt inset, so reading the view undercounts the width `setPosition`
    /// set and stores (and restores) the sidebar 8 pt narrower than the
    /// user left it.
    func sidebarWidth(of item: NSSplitViewItem) -> CGFloat {
        Self.paneWidth(of: item.viewController.view, in: splitView)
    }

    /// The width of the arranged subview of `splitView` that holds `view`,
    /// or `view`'s own when it isn't in one.
    static func paneWidth(of view: NSView, in splitView: NSSplitView) -> CGFloat {
        splitView.arrangedSubviews.first { view === $0 || view.isDescendant(of: $0) }?.frame.width ?? view.frame.width
    }

    /// Whether `setPosition(_:ofDividerAt:)` can actually take effect.
    private var isReadyToPositionDivider: Bool {
        view.window != nil && splitView.bounds.width > 0
    }

    /// Clears the guard on the next main-queue turn. When
    /// `recordingAppliedWidth` is true, that turn first settles the pending
    /// layout and records the width the sidebar got while the guard still
    /// covers any resize callback it delivers.
    private func clearProgrammaticWidthFlagSoon(recordingAppliedWidth: Bool = false) {
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            if recordingAppliedWidth { recordAppliedWidth() }
            isApplyingProgrammaticWidth = false
        }
    }

    /// Settles the layout `setPosition` asked for -- one AppKit was about
    /// to run anyway, so nothing visibly moves (D-145) -- and records the
    /// sidebar's width from it. Runs on a later main-queue turn, never
    /// inside a layout pass. A sidebar collapsed meanwhile (⌘⇧L, the
    /// terminal floor) keeps a stale frame, so it records nothing.
    private func recordAppliedWidth() {
        guard isReadyToPositionDivider else { return }
        view.layoutSubtreeIfNeeded()
        guard let sidebarItem, !sidebarItem.isCollapsed else { return }
        lastPersistedWidth = sidebarWidth(of: sidebarItem)
    }

    /// Persists the sidebar's width when the user moves its divider, as
    /// long as the sidebar isn't collapsed and the width actually moved: a
    /// mouse drag, or an adjustment through `setPosition(_:ofDividerAt:)`.
    ///
    /// Only a divider move counts (B-089). A window resize also reaches
    /// here: once the terminal is at its minimum, narrowing the window
    /// squeezes the sidebar, and widening gives the width back. Neither is
    /// the user's width, so neither is persisted, nor recorded as
    /// `lastPersistedWidth`. Programmatic width changes we make ourselves
    /// are excluded via `isApplyingProgrammaticWidth`.
    ///
    /// Nor does a layout before the stored width is applied (B-084): the
    /// split view isn't in a window yet, or still holds `pendingWidth`, so
    /// the width it reports is the minimum or fitting width, and persisting
    /// it would lose the stored width at the next launch. The pending path
    /// doesn't raise `isApplyingProgrammaticWidth`; the `pendingWidth ==
    /// nil` check is what guards those layouts, so it must stay. A split
    /// that never reaches a window keeps its pending width and never
    /// persists.
    override func splitViewDidResizeSubviews(_ notification: Notification) {
        super.splitViewDidResizeSubviews(notification)
        persistDockWidth(notification.userInfo)

        // Only the sidebar's own divider is a sidebar-width choice: one that pushes it from the terminal's side isn't.
        guard Self.isSidebarDividerMove(notification.userInfo) else { return }
        guard !isApplyingProgrammaticWidth, pendingWidth == nil, isReadyToPositionDivider else { return }
        guard let sidebarItem, !sidebarItem.isCollapsed else { return }
        let width = sidebarWidth(of: sidebarItem)
        guard LeoSidebarSplitMetrics.shouldPersist(newWidth: width, lastPersistedWidth: lastPersistedWidth, isCollapsed: false) else {
            return
        }
        lastPersistedWidth = width
        onDividerWidthChange?(width)
    }

    /// `NSSplitView.didResizeSubviewsNotification`'s user info. AppKit
    /// documents `NSSplitViewDividerIndex`, but posts it for each divider on
    /// ordinary layouts too. `NSSplitViewUserResizeKey` is undocumented;
    /// AppKit adds it when a divider's position was set -- 1 for a mouse
    /// drag, 0 for `setPosition(_:ofDividerAt:)` -- and omits it from
    /// window-resize layouts. `aMouseDragOnTheDividerIsStored` and
    /// `aWindowResizeThatClampsTheSidebarStoresNothing` fail if that
    /// changes.
    enum ResizeInfoKey {
        static let dividerIndex = "NSSplitViewDividerIndex"
        static let userResize = "NSSplitViewUserResizeKey"
    }

    /// Whether a resize notification is the sidebar's own divider (index 0)
    /// being moved, as opposed to a layout.
    private static func isSidebarDividerMove(_ userInfo: [AnyHashable: Any]?) -> Bool {
        guard let userInfo, userInfo[ResizeInfoKey.userResize] != nil else { return false }
        return (userInfo[ResizeInfoKey.dividerIndex] as? Int) == 0
    }
}

extension NSViewController {
    /// The window split this controller sits in, however deep: a pane's
    /// container is in a dock slot (B-439), maybe in the bottom dock.
    var enclosingLeoSplit: LeoSplitViewController? {
        var ancestor = parent
        while let current = ancestor {
            if let split = current as? LeoSplitViewController { return split }
            ancestor = current.parent
        }
        return nil
    }

    /// Collapses or shows this controller's own split item (the browser's
    /// or the editor's). Showing it makes room for it first, and with
    /// `openingAtHalfWidth` then widens it to half of what it shares with
    /// the terminal. A row's pane inside a container (B-274) asks the
    /// container, which acts only for the row on screen.
    ///
    /// A container in a dock slot (B-439) asks the slot; a slot in the
    /// bottom dock asks the dock, which closes as a whole once its columns are.
    func setLeoSplitItemCollapsed(_ collapsed: Bool, openingAtHalfWidth: Bool = false) {
        if let container = parent as? LeoRowPaneContainerViewController {
            return container.childRequestsCollapsed(self, collapsed, openingAtHalfWidth: openingAtHalfWidth)
        }
        if let slot = parent as? LeoDockSlotViewController {
            return slot.setLeoSplitItemCollapsed(collapsed, openingAtHalfWidth: openingAtHalfWidth)
        }
        if let bottom = parent as? LeoBottomDockViewController, let item = bottom.splitViewItem(for: self) {
            return bottom.setItem(item, collapsed: collapsed)
        }
        if let frame = parent as? LeoDetailFrameController, let item = frame.splitViewItem(for: self) {
            return frame.setItem(item, collapsed: collapsed)
        }
        // Files' tabs in the terminal's place (an IDE layout) never collapse.
        if let terminalDock = parent as? LeoTerminalDockController, terminalDock.isShowingMainArea(self) { return }
        guard let split = parent as? NSSplitViewController, let item = split.splitViewItem(for: self), item.isCollapsed != collapsed else { return }
        let leoSplit = split as? LeoSplitViewController
        if !collapsed { leoSplit?.makeRoom(forShowing: item) }
        item.isCollapsed = collapsed
        leoSplit?.updateRightDockMinimum()
        if !collapsed, openingAtHalfWidth { leoSplit?.openAtHalfWidth(item) }
    }
}

/// Which side panes the split builds, and from what: a window's rows'
/// panes, or (tests) one editor and browser standing in for them.
@MainActor private struct LeoSidePanes {
    let panes: LeoRowPanes?
    let hasEditor: Bool
    let hasBrowser: Bool

    init(editor: LeoEditorTabs?, browser: LeoWorkspaceBrowserModel?, panes: LeoRowPanes?) {
        hasEditor = panes != nil || editor != nil
        hasBrowser = panes != nil || browser != nil
        guard panes == nil, editor != nil || browser != nil else {
            self.panes = panes
            return
        }
        let makeAccess = LeoWindowSession.noFileAccess
        let editor = editor ?? LeoEditorTabs(makeAccess: makeAccess)
        let pane = LeoRowPane(tabs: editor, browser: browser ?? LeoWorkspaceBrowserModel(makeAccess: makeAccess) { try await editor.open($0) })
        self.panes = LeoRowPanes(startScreen: pane)
    }
}
