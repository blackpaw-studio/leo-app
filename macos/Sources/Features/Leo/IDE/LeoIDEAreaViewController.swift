import AppKit

/// The IDE layout's main area (engine spec 1a/1b, step 13b): Files' outline
/// leading and its tab strip (the editor groups) trailing, in the terminal
/// column's place while the agent's own terminal sits in the drawer. Its
/// columns are dock slots, so Files' containers move in and out of it with
/// `LeoDockSlotViewController.host(_:)`, views and all.
///
/// The outline collapses while Files has nothing to show; the strip never
/// does, so a row with no file open still reads as an editor, not as an
/// outline stretched across the window.
///
/// Like the other Leo splits it implements none of the legacy
/// `NSSplitViewDelegate` sizing methods (they crash `NSSplitViewController`
/// at launch), and its holds sit just under the terminal column's 250, as
/// the bottom dock's do: a nested split's holds act on the window split
/// too, and at 250 or over they'd fight the right dock for the column.
final class LeoIDEAreaViewController: NSSplitViewController {
    /// The outline's width the first time it opens in a window.
    static let openingOutlineWidth: CGFloat = 260

    let outlineItem: NSSplitViewItem
    let stripItem: NSSplitViewItem
    /// The outline opened before the view could size it.
    private var pendingOutlineWidth = true

    init(outline: LeoDockSlotViewController, strip: LeoDockSlotViewController) {
        outlineItem = NSSplitViewItem(viewController: outline)
        outlineItem.canCollapse = false
        outlineItem.isCollapsed = true
        outlineItem.holdingPriority = LeoBottomDockViewController.outlineHoldingPriority
        outlineItem.minimumThickness = LeoWorkspaceBrowserViewController.minimumWidth
        stripItem = NSSplitViewItem(viewController: strip)
        stripItem.canCollapse = false
        stripItem.holdingPriority = LeoBottomDockViewController.stripHoldingPriority
        stripItem.minimumThickness = LeoPaneDockMetrics.minimumSize
        super.init(nibName: nil, bundle: nil)
        splitView.isVertical = true
        splitView.dividerStyle = .thin
        addSplitViewItem(outlineItem)
        addSplitViewItem(stripItem)
    }

    required init?(coder: NSCoder) { nil }

    /// A column's slot asked to show or hide it: only the outline hides.
    func setItem(_ item: NSSplitViewItem, collapsed: Bool) {
        guard item === outlineItem, item.isCollapsed != collapsed else { return }
        item.isCollapsed = collapsed
    }

    private var isReadyToPosition: Bool { view.window != nil && splitView.bounds.width > 0 }

    /// The outline opens at `openingOutlineWidth` once, when the area first
    /// lays out in a window with it showing; after that it keeps the
    /// user's width. `setPosition` waits for the window, and runs outside
    /// this layout pass.
    override func viewDidLayout() {
        super.viewDidLayout()
        guard pendingOutlineWidth, isReadyToPosition, !outlineItem.isCollapsed else { return }
        pendingOutlineWidth = false
        DispatchQueue.main.async { [weak self] in
            guard let self, isReadyToPosition, !outlineItem.isCollapsed else { return }
            splitView.setPosition(Self.openingOutlineWidth, ofDividerAt: 0)
        }
    }
}
