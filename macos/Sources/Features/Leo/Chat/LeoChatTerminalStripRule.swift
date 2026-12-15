import Foundation

/// When the chat shows its live terminal strip. Pure, so each case is tested
/// without a window.
enum LeoChatTerminalStripRule {
    /// The strip shows when the mode wants it for what is on screen, a terminal
    /// surface exists to read, and the user has not hidden it.
    static func stripVisible(
        mode: LeoLiveTerminalMode, chatOnScreen: Bool, terminalOnScreen: Bool, hasSurface: Bool, userHidden: Bool
    ) -> Bool {
        !userHidden && isWanted(mode: mode, chatOnScreen: chatOnScreen, terminalOnScreen: terminalOnScreen, hasSurface: hasSurface)
    }

    /// The "Live" pill that brings a hidden strip back: shown exactly when the
    /// user's hiding is the only thing keeping the strip away.
    static func offersLiveButton(
        mode: LeoLiveTerminalMode, chatOnScreen: Bool, terminalOnScreen: Bool, hasSurface: Bool, userHidden: Bool
    ) -> Bool {
        userHidden && isWanted(mode: mode, chatOnScreen: chatOnScreen, terminalOnScreen: terminalOnScreen, hasSurface: hasSurface)
    }

    /// Whether the feed reads the terminal: only while the strip is up, the
    /// window is visible, and no file viewer covers the thread.
    static func shouldPoll(stripVisible: Bool, isWindowVisible: Bool, isFileViewerOpen: Bool) -> Bool {
        stripVisible && isWindowVisible && !isFileViewerOpen
    }

    /// Whether the agent's terminal-and-chat column is on screen at all. In the
    /// classic layout it always is; in an IDE layout the column is the pane's
    /// Agent tab, which counts only while the pane is open on that tab.
    static func isAgentColumnOnScreen(
        placement: LeoIDEPlacement, isPaneShown: Bool, isExpanded: Bool, selectedTabID: String?
    ) -> Bool {
        guard placement.isIDE else { return true }
        return isPaneShown && isExpanded && selectedTabID == LeoAgentPaneTab.agentID
    }

    private static func isWanted(
        mode: LeoLiveTerminalMode, chatOnScreen: Bool, terminalOnScreen: Bool, hasSurface: Bool
    ) -> Bool {
        guard chatOnScreen, hasSurface else { return false }
        switch mode {
        case .off: return false
        case .always: return true
        case .whenHidden: return !terminalOnScreen
        }
    }
}
