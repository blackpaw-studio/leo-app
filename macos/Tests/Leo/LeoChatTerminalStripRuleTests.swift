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
        #expect(!offered(.off))
        #expect(!offered(terminal: true))
        #expect(!offered(surface: false))
        #expect(!offered(chat: false))
        #expect(offered(.always, terminal: true))
    }

    @Test(arguments: [
        (true, true, false, true),
        (false, true, false, false),
        (true, false, false, false),
        (true, true, true, false),
    ])
    func pollsOnlyWhileTheStripIsUpTheWindowIsVisibleAndNoFileViewerIsOpen(
        stripVisible: Bool, windowVisible: Bool, viewerOpen: Bool, expected: Bool
    ) {
        #expect(
            LeoChatTerminalStripRule.shouldPoll(
                stripVisible: stripVisible, isWindowVisible: windowVisible, isFileViewerOpen: viewerOpen) == expected)
    }

    private struct ColumnCase {
        let placement: LeoIDEPlacement
        let isPaneShown: Bool
        let isExpanded: Bool
        let tab: String?
        let isOnScreen: Bool
    }

    @Test(arguments: [
        ColumnCase(placement: .classic, isPaneShown: false, isExpanded: false, tab: nil, isOnScreen: true),
        ColumnCase(placement: .classic, isPaneShown: true, isExpanded: true, tab: LeoAgentPaneTab.terminalID, isOnScreen: true),
        ColumnCase(placement: .dock, isPaneShown: true, isExpanded: true, tab: LeoAgentPaneTab.agentID, isOnScreen: true),
        ColumnCase(placement: .split, isPaneShown: true, isExpanded: true, tab: LeoAgentPaneTab.agentID, isOnScreen: true),
        ColumnCase(placement: .dock, isPaneShown: true, isExpanded: false, tab: LeoAgentPaneTab.agentID, isOnScreen: false),
        ColumnCase(placement: .dock, isPaneShown: true, isExpanded: true, tab: LeoAgentPaneTab.terminalID, isOnScreen: false),
        ColumnCase(placement: .dock, isPaneShown: true, isExpanded: true, tab: "plugin.other", isOnScreen: false),
        ColumnCase(placement: .dock, isPaneShown: true, isExpanded: true, tab: nil, isOnScreen: false),
        ColumnCase(placement: .dock, isPaneShown: false, isExpanded: true, tab: LeoAgentPaneTab.agentID, isOnScreen: false),
    ])
    private func agentColumnIsOnScreenAccordingToPlacement(_ column: ColumnCase) {
        #expect(
            LeoChatTerminalStripRule.isAgentColumnOnScreen(
                placement: column.placement, isPaneShown: column.isPaneShown, isExpanded: column.isExpanded,
                selectedTabID: column.tab) == column.isOnScreen)
    }
}
