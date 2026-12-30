import AppKit
import Carbon.HIToolbox

/// Window ▸ Back and Forward (⌃⌘[ / ⌃⌘]).
enum LeoHistoryMenu {
    /// Their shortcuts are fixed ones, so they win over the terminal, dimmed or not.
    @MainActor static func sync(back: NSMenuItem?, forward: NSMenuItem?, manager: Ghostty.MenuShortcutManager) {
        if let back { manager.registerFixedShortcut(back, physicalKeyCode: UInt16(kVK_ANSI_LeftBracket), reserved: true) }
        if let forward { manager.registerFixedShortcut(forward, physicalKeyCode: UInt16(kVK_ANSI_RightBracket), reserved: true) }
    }

    /// Enabled exactly when the sidebar's button is. Nil for other items.
    @MainActor static func isEnabled(_ action: Selector?, buttons: LeoHistoryButtons?) -> Bool? {
        switch action {
        case #selector(TerminalController.goBackInLeoHistory(_:)): buttons?.back != nil
        case #selector(TerminalController.goForwardInLeoHistory(_:)): buttons?.forward != nil
        default: nil
        }
    }
}

extension TerminalController {
    @IBAction func goBackInLeoHistory(_ sender: Any?) { goInLeoHistory(.back) }

    @IBAction func goForwardInLeoHistory(_ sender: Any?) { goInLeoHistory(.forward) }

    private func goInLeoHistory(_ direction: LeoNavigationHistory.Direction) {
        guard let leoSession, let model = leoRuntime?.model else { return }
        LeoHistoryCommands.go(direction, history: leoSession.history, model: model, terminals: leoSession.terminals, from: leoSession.id)
    }

    /// Returns nil for items that aren't Back or Forward.
    func validateLeoHistoryMenuItem(_ item: NSMenuItem) -> Bool? {
        LeoHistoryMenu.isEnabled(item.action, buttons: leoSession?.history.buttons)
    }
}
