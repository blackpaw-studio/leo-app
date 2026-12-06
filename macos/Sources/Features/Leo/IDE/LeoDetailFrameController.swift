import AppKit

/// The window split's detail item while Files can put the row in an IDE
/// layout (step 13b): the detail column alone, or, in 1a and 1b, Files'
/// outline beside it at the column's full height (mockups 01a/01b). The
/// navigator then runs the window's height, and the column's drawer sits
/// under the editor only (1a) or beside it (1b).
///
/// The outline's item joins the split only in an IDE layout, so the
/// classic layout is the column alone: no divider, nothing to size. Its
/// slot is a dock slot, so Files' outline moves in and out with
/// `LeoDockSlotViewController.host(_:)`, views and all. It collapses while
/// Files has no outline to show.
///
/// Like the other Leo splits it implements none of the legacy
/// `NSSplitViewDelegate` sizing methods (they crash `NSSplitViewController`
/// at launch). Its holds sit in the window split's band, just over the
/// detail's 250: under 250, constraints at the default priority outrank
/// them, the column drops to its minimum and the outline takes the rest.
/// A nested split's holds act on the window split too, so they stay under
/// the right dock's (255, 256) and the sidebar's (260), which still win.
final class LeoDetailFrameController: NSSplitViewController {
    /// The outline's width until the user drags it.
    static let openingOutlineWidth: CGFloat = 260
    /// The column gives way first when the frame resizes; the outline keeps its width.
    static let columnHoldingPriority = NSLayoutConstraint.Priority(251)
    static let outlineHoldingPriority = NSLayoutConstraint.Priority(252)

    let column: LeoDetailColumnController
    let outlineItem: NSSplitViewItem
    private let columnItem: NSSplitViewItem
    /// The outline's width to open at: the opening width, then the user's.
    private var outlineWidth = openingOutlineWidth
    /// The outline showed before the view could size it.
    private var pendingOutlineWidth = false

    init(column: LeoDetailColumnController, outline: LeoDockSlotViewController) {
        self.column = column
        columnItem = NSSplitViewItem(viewController: column)
        columnItem.canCollapse = false
        columnItem.holdingPriority = Self.columnHoldingPriority
        columnItem.minimumThickness = LeoPaneDockMetrics.minimumSize
        outlineItem = NSSplitViewItem(viewController: outline)
        outlineItem.canCollapse = false
        outlineItem.isCollapsed = true
        outlineItem.holdingPriority = Self.outlineHoldingPriority
        outlineItem.minimumThickness = LeoWorkspaceBrowserViewController.minimumWidth
        super.init(nibName: nil, bundle: nil)
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        addSplitViewItem(columnItem)
    }

    required init?(coder: NSCoder) { nil }

    /// The outline's item is in the split (an IDE layout).
    var isOutlineInSplit: Bool { splitViewItems.contains(outlineItem) }

    /// Adds the outline's item ahead of the column, or takes it out,
    /// keeping the width it had.
    func showOutline(_ shown: Bool) {
        guard shown != isOutlineInSplit else { return }
        if shown {
            insertSplitViewItem(outlineItem, at: 0)
            requestOutlineWidth()
        } else {
            rememberOutlineWidth()
            removeSplitViewItem(outlineItem)
        }
    }

    /// A slot asked to show or hide its item: only the outline hides.
    func setItem(_ item: NSSplitViewItem, collapsed: Bool) {
        guard item === outlineItem, item.isCollapsed != collapsed else { return }
        if collapsed { rememberOutlineWidth() }
        item.isCollapsed = collapsed
        if !collapsed { requestOutlineWidth() }
    }

    private var isOutlineShown: Bool { isOutlineInSplit && !outlineItem.isCollapsed }
    private var isReadyToPosition: Bool { view.window != nil && splitView.bounds.width > 0 }

    private func rememberOutlineWidth() {
        guard isOutlineShown, isReadyToPosition else { return }
        let width = outlineItem.viewController.view.frame.width
        if width >= outlineItem.minimumThickness - 0.5 { outlineWidth = width }
    }

    private func requestOutlineWidth() {
        pendingOutlineWidth = true
        view.needsLayout = true
    }

    /// The outline opens at `outlineWidth` once it lays out in a window
    /// showing. `setPosition` waits for the window, and runs outside this
    /// layout pass.
    override func viewDidLayout() {
        super.viewDidLayout()
        guard pendingOutlineWidth, isReadyToPosition, isOutlineShown else { return }
        pendingOutlineWidth = false
        DispatchQueue.main.async { [weak self] in
            guard let self, isReadyToPosition, isOutlineShown else { return }
            splitView.setPosition(outlineWidth, ofDividerAt: 0)
        }
    }
}
