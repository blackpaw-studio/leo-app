import AppKit
import Carbon.HIToolbox

/// Agents ▸ Search in Workspace… owns ⇧⌘F.
///
/// Ghostty's default keybinds put `end_search` on ⇧⌘F too. Left alone, the menu sync would give
/// ⇧⌘F to Edit ▸ Find ▸ Hide Find Bar (it wins while the editor's find bar is open), and a
/// terminal would handle the key itself as `end_search` and never reach the menu. So Hide Find Bar
/// is never synced to `end_search` (it keeps no shortcut), and ⇧⌘F is dispatched to Search in
/// Workspace by physical key, as ⌘, goes to Settings… (see `LeoSettingsMenuShortcut`). Esc still
/// closes the terminal's search bar: it is no menu shortcut and stays with the surface.
enum LeoSearchMenuShortcut {
    @MainActor static func sync(search: NSMenuItem?, hideFindBar: NSMenuItem?, manager: Ghostty.MenuShortcutManager) {
        hideFindBar?.keyEquivalent = ""
        hideFindBar?.keyEquivalentModifierMask = []
        guard let search else { return }
        manager.registerFixedShortcut(search, physicalKeyCode: UInt16(kVK_ANSI_F))
    }
}
