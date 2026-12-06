import AppKit
import Combine

/// The detail column when plugins can contribute a pane: the terminal or chat
/// over the agent pane, in a split. The pane's thickness is 30 pt
/// collapsed (min and max both), and between the drawer's minimum and half the
/// column expanded. With no agent or no tab the pane item is collapsed away.
///
/// In the IDE layouts (engine spec 1a/1b, step 13b) the column's top hosts
/// Files' editor groups instead, its outline joins the enclosing
/// `LeoDetailFrameController` beside the column at full height, and the
/// agent's own terminal column moves into the pane as its Agent tab: in 1b
/// the split turns side by side, the pane on the right at full height.
///
/// Like `LeoSplitViewController`, it implements none of the legacy
/// `NSSplitViewDelegate` sizing methods, which opt the split view out of the
/// constraint-based layout `NSSplitViewController` requires (and crash the
/// app at launch): thickness limits and holding priorities do the clamping.
@MainActor final class LeoDetailColumnController: NSSplitViewController {
    let terminalItem: NSSplitViewItem
    let paneItem: NSSplitViewItem
    let paneViewController: LeoAgentPaneViewController
    private let model: LeoAgentPaneModel
    /// What the IDE layouts move; nil without Files.
    let ide: LeoIDEHosting?
    /// Where the row sits now. The re-parenting state lives here, not in the
    /// pane's model: the window's session rebuilds that when plugins change.
    private(set) var placement: LeoIDEPlacement = .classic
    /// The pane's width beside the editor (1b), as the user last dragged it;
    /// nil opens it at a share of the column. Not persisted.
    private var sideBySidePaneWidth: CGFloat?
    private var subscriptions: Set<AnyCancellable> = []
    /// The pane thickness last put in place by us (not the user's drag).
    private var appliedThickness: CGFloat?
    private var isApplying = false
    /// The column length at the last divider notification: a change means the window moved the divider.
    private var lastColumnLength: CGFloat?

    init(detail: NSViewController, model: LeoAgentPaneModel, ide: LeoIDEHosting? = nil) {
        self.model = model
        self.ide = ide
        terminalItem = NSSplitViewItem(viewController: detail)
        terminalItem.holdingPriority = LeoAgentPaneSplitMetrics.terminalHoldingPriority
        paneViewController = LeoAgentPaneViewController(model: model)
        paneItem = NSSplitViewItem(viewController: paneViewController)
        paneItem.holdingPriority = LeoAgentPaneSplitMetrics.paneHoldingPriority
        // A drag below the minimum must never collapse the pane (tab bar included);
        // `isCollapsed` set from code still hides it when there is nothing to show.
        paneItem.canCollapse = false
        paneItem.isCollapsed = true
        super.init(nibName: nil, bundle: nil)
        splitView.isVertical = false
        splitView.dividerStyle = .thin
        addSplitViewItem(terminalItem)
        addSplitViewItem(paneItem)
        model.objectWillChange
            .receive(on: DispatchQueue.main)
            .sink { [weak self] in self?.applyModel() }
            .store(in: &subscriptions)
        // The keyboard's way back to the main view while the agent is in the drawer.
        model.focusEditor = { [weak dock = ide?.dock] in dock?.focus(.files) }
        observeIDE()
    }

    required init?(coder: NSCoder) { nil }

    /// Side by side (1b): the pane on the right, its thickness a width.
    var isSideBySide: Bool { splitView.isVertical }
    /// The column's length across the divider: its height, or its width side by side.
    private var columnLength: CGFloat { isSideBySide ? splitView.bounds.width : splitView.bounds.height }
    private var isReadyToPosition: Bool { view.window != nil && columnLength > 0 }

    // MARK: Applying the model

    private func applyModel() {
        let shown = model.isShown
        if paneItem.isCollapsed == shown { paneItem.isCollapsed = !shown }
        applyLimits()
        positionDivider()
    }

    private func applyLimits() {
        let limits = isSideBySide
            ? LeoIDESplitMetrics.paneLimits(columnWidth: columnLength)
            : LeoAgentPaneSplitMetrics.limits(isExpanded: model.isExpanded, columnHeight: columnLength)
        paneItem.minimumThickness = limits.min
        paneItem.maximumThickness = limits.max
    }

    private var wantedThickness: CGFloat {
        if isSideBySide { return LeoIDESplitMetrics.paneWidth(remembered: sideBySidePaneWidth, columnWidth: columnLength) }
        return model.isExpanded ? model.state.displayedHeight(columnHeight: columnLength) : LeoAgentPaneState.collapsedHeight
    }

    /// Puts the pane at its collapsed or remembered thickness. Until the view is
    /// in a window, `setPosition` is silently dropped, so it waits for `viewDidLayout`.
    private func positionDivider() {
        guard model.isShown, isReadyToPosition else { return }
        let wanted = wantedThickness
        guard abs((appliedThickness ?? -1) - wanted) > 0.5 else { return }
        isApplying = true
        // Loosen the limits for the move, then restore them.
        paneItem.minimumThickness = 0
        paneItem.maximumThickness = NSSplitViewItem.unspecifiedDimension
        splitView.setPosition(
            LeoAgentPaneSplitMetrics.dividerPosition(
                paneHeight: wanted, columnHeight: columnLength, dividerThickness: splitView.dividerThickness),
            ofDividerAt: 0)
        applyLimits()
        appliedThickness = wanted
        DispatchQueue.main.async { [weak self] in self?.isApplying = false }
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        applyLimits()
        positionDivider()
    }

    // MARK: The user's drag

    override func splitViewDidResizeSubviews(_ notification: Notification) {
        super.splitViewDidResizeSubviews(notification)
        let columnLength = columnLength
        defer { lastColumnLength = columnLength }
        guard !isApplying, model.isExpanded, isReadyToPosition, !paneItem.isCollapsed else { return }
        let frame = paneItem.viewController.view.frame
        let thickness = isSideBySide ? frame.width : frame.height
        guard LeoAgentPaneSplitMetrics.shouldPersistHeight(
            height: thickness, appliedHeight: appliedThickness, columnHeight: columnLength,
            previousColumnHeight: lastColumnLength, isLiveResize: view.inLiveResize)
        else { return }
        appliedThickness = thickness
        if isSideBySide {
            sideBySidePaneWidth = thickness
        } else {
            model.setHeight(thickness, columnHeight: columnLength)
        }
    }

    // MARK: The IDE layouts

    /// Puts the row in `next` (step 13b). Entering an IDE layout, the
    /// outline's item joins the frame beside the column, Files' tabs take
    /// the terminal column's place, Files' containers move into those two
    /// slots, and that same terminal column becomes the pane's Agent tab
    /// body; leaving undoes each in reverse. The slots are in place before
    /// Files moves, so each can show or hide its item. The keyboard stays
    /// in the agent's terminal if it was there.
    private func applyPlacement(_ next: LeoIDEPlacement) {
        guard next != placement, let ide, let strip = ide.dock.ideStrip else { return }
        let previous = placement
        let agentColumn = ide.dock.terminalDock.dropHost
        let focus = LeoIDEFocusMemo(keyboardIn: agentColumn.view)
        placement = next
        if !previous.isIDE {
            frame?.showOutline(true)
            ide.dock.terminalDock.showMainArea(strip)
            ide.dock.setIDE(true)
            model.setPlacement(next)
            paneViewController.agentBody = agentColumn
        } else if !next.isIDE {
            paneViewController.agentBody = nil
            ide.dock.setIDE(false)
            ide.dock.terminalDock.showMainArea(nil)
            frame?.showOutline(false)
            model.setPlacement(next)
        } else {
            model.setPlacement(next)
        }
        setSideBySide(next == .split)
        updateSidebar(from: previous, to: next)
        applyModel()
        focus?.restore()
    }

    private func setSideBySide(_ sideBySide: Bool) {
        guard splitView.isVertical != sideBySide else { return }
        splitView.isVertical = sideBySide
        // The thickness now runs the other way: nothing applied, nothing to compare with.
        appliedThickness = nil
        lastColumnLength = nil
        updatePaneTopInset(toolbarHeight: ide?.toolbarInset?.height ?? 0)
    }

    /// Side by side, the pane runs up to the window's top: its tab bar clears the toolbar.
    private func updatePaneTopInset(toolbarHeight: CGFloat) {
        paneViewController.setTopInset(isSideBySide ? toolbarHeight : 0)
    }

    /// The detail item around the column when Files is there: it holds the outline.
    private var frame: LeoDetailFrameController? { parent as? LeoDetailFrameController }

    /// 1b collapses the agents sidebar; leaving it brings back only a sidebar it collapsed.
    private func updateSidebar(from previous: LeoIDEPlacement, to next: LeoIDEPlacement) {
        if next == .split, previous != .split {
            enclosingLeoSplit?.collapseSidebarForIDE()
        } else if previous == .split, next != .split {
            enclosingLeoSplit?.restoreSidebarAfterIDE()
        }
    }

    private func observeIDE() {
        guard let ide else { return }
        ide.placements
            .sink { [weak self] in self?.applyPlacement($0) }
            .store(in: &subscriptions)
        ide.toolbarInset?.$height
            // `@Published` sends before it stores: the value is the new height.
            .sink { [weak self] in self?.updatePaneTopInset(toolbarHeight: $0) }
            .store(in: &subscriptions)
    }
}
