import Testing

@testable import Ghostty

/// When the chat's live terminal strip shows: the setting, what is on screen,
/// whether a terminal surface exists, and whether the user hid it.
struct LeoChatTerminalStripRuleTests {
    private func visible(
        _ mode: LeoLiveTerminalMode, chat: Bool = true, terminal: Bool, surface: Bool = true, hidden: Bool = false
    ) -> Bool {
        LeoChatTerminalStripRule.stripVisible(
            mode: mode, chatOnScreen: chat, terminalOnScreen: terminal, hasSurface: surface, userHidden: hidden)
    }

    @Test(arguments: [
        (LeoLiveTerminalMode.whenHidden, false, true),
        (.whenHidden, true, false),
        (.always, false, true),
        (.always, true, true),
        (.off, false, false),
        (.off, true, false),
    ] as [(LeoLiveTerminalMode, Bool, Bool)])
    func modeDecidesByWhetherTheTerminalIsOnScreen(mode: LeoLiveTerminalMode, terminalOnScreen: Bool, expected: Bool) {
        #expect(visible(mode, terminal: terminalOnScreen) == expected)
    }

    @Test(arguments: LeoLiveTerminalMode.allCases)
    func neverShowsWithoutTheChatOnScreen(mode: LeoLiveTerminalMode) {
        #expect(!visible(mode, chat: false, terminal: false))
    }

    @Test(arguments: LeoLiveTerminalMode.allCases)
    func neverShowsWithoutATerminalSurface(mode: LeoLiveTerminalMode) {
        #expect(!visible(mode, terminal: false, surface: false))
    }

    @Test(arguments: LeoLiveTerminalMode.allCases)
    func neverShowsOnceTheUserHidIt(mode: LeoLiveTerminalMode) {
        #expect(!visible(mode, terminal: false, hidden: true))
    }

    @Test func liveButtonIsOfferedOnlyWhenTheUserHidingIsTheOnlyBlocker() {
        func offered(
            _ mode: LeoLiveTerminalMode = .whenHidden, chat: Bool = true, terminal: Bool = false,
            surface: Bool = true, hidden: Bool = true
        ) -> Bool {
            LeoChatTerminalStripRule.offersLiveButton(
                mode: mode, chatOnScreen: chat, terminalOnScreen: terminal, hasSurface: surface, userHidden: hidden)
        }
        #expect(offered())
        #expect(!offered(hidden: false))
        #expect(!offered(mode: .off))
        #expect(!offered(terminal: true))
        #expect(!offered(surface: false))
        #expect(!offered(chat: false))
        #expect(offered(mode: .always, terminal: true))
    }

    @Test(arguments: [
        (LeoIDEPlacement.classic, false, false, nil, true),
        (.classic, true, true, LeoAgentPaneTab.terminalID, true),
        (.dock, true, true, LeoAgentPaneTab.agentID, true),
        (.split, true, true, LeoAgentPaneTab.agentID, true),
        (.dock, true, false, LeoAgentPaneTab.agentID, false),
        (.dock, true, true, LeoAgentPaneTab.terminalID, false),
        (.dock, true, true, "plugin.other", false),
        (.dock, true, true, nil, false),
        (.dock, false, true, LeoAgentPaneTab.agentID, false),
    ] as [(LeoIDEPlacement, Bool, Bool, String?, Bool)])
    func agentColumnIsOnScreenAccordingToPlacement(
        placement: LeoIDEPlacement, shown: Bool, expanded: Bool, tab: String?, expected: Bool
    ) {
        #expect(
            LeoChatTerminalStripRule.isAgentColumnOnScreen(
                placement: placement, isPaneShown: shown, isExpanded: expanded, selectedTabID: tab) == expected)
    }
}
