import AppKit

/// IDE layout 1b and the agents sidebar (step 13b): entering 1b collapses
/// the sidebar, and leaving 1b brings back only a sidebar it collapsed. A
/// sidebar already hidden stays hidden, and once the user shows or hides it
/// meanwhile (`forgetFloorCollapse`) it's theirs. Like the terminal floor's
/// collapse, neither is the user's preference: the session hears it through
/// `onSidebarAutoCollapse` / `onSidebarAutoRestore`, which persist nothing.
extension LeoSplitViewController {
    func collapseSidebarForIDE() {
        guard let sidebarItem, !sidebarItem.isCollapsed else { return }
        ideCollapsedSidebarWidth = sidebarWidth(of: sidebarItem)
        sidebarItem.isCollapsed = true
        lastKnownVisible = false
        onSidebarAutoCollapse()
    }

    func restoreSidebarAfterIDE() {
        guard let width = ideCollapsedSidebarWidth else { return }
        ideCollapsedSidebarWidth = nil
        guard let sidebarItem, sidebarItem.isCollapsed else { return }
        isApplyingProgrammaticWidth = true
        sidebarItem.isCollapsed = false
        lastKnownVisible = true
        applyProgrammaticWidth(width)
        onSidebarAutoRestore()
    }
}
