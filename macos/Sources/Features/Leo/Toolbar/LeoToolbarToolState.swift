import LeoKit

/// What the toolbar's three tool toggles (Files, Browser, Agent Pane) show,
/// folded from the panels' own state, and what a click on each does. Pure:
/// `TerminalController+Leo` builds one on every change and pushes it to the
/// toolbar; the menu bar's Show/Hide titles read the same value.
///
/// With no agent shown (a plain terminal, the start screen) every toggle is
/// disabled, the rule Interrupt follows (the Agent Pane toggle still shows
/// the pane's state). The Agent Pane also needs tabs to
/// show (`paneShown`). A toggle the setting removes (the
/// Browser, with Agent browser off) is not present rather than disabled.
struct LeoToolbarToolState: Equatable {
    struct Tool: Equatable {
        let isPresent: Bool
        let isEnabled: Bool
        let isOn: Bool
    }

    /// What clicking the Files toggle does: it flips between open and
    /// closed (⌥⌘B keeps its extra focus step).
    enum FilesStep: Equatable { case open, close }

    /// What clicking the Browser toggle does. Turning it off with editor
    /// tabs open shows the editor, so the browser stays open behind it;
    /// without tabs it closes the browser, as the browser's own Close does.
    enum BrowserStep: Equatable { case open, showEditor, close }

    /// What the Changes button needs: the list-time totals (an untracked file's count is provisional
    /// until its diff loads) and whether the Changes tab is in front.
    struct ChangesInfo: Equatable {
        let totals: LeoChangeTotals
        let isFront: Bool

        /// The button for `model`'s row; nil until the folder is known to be a repository (loaded, or
        /// its root found once), so it never shows during a first load that then turns out not to be one.
        @MainActor static func make(for model: LeoChangesModel, isFront: Bool) -> ChangesInfo? {
            guard model.phase == .ready || model.root != nil else { return nil }
            return ChangesInfo(totals: model.totals, isFront: isFront)
        }

        /// "Changes +142 −37"; just "Changes" while nothing is counted.
        var label: String {
            guard totals.additions > 0 || totals.deletions > 0 else { return "Changes" }
            return "Changes +\(totals.additions) \u{2212}\(totals.deletions)"
        }
    }

    let files: Tool
    let browser: Tool
    let agentPane: Tool
    /// The IDE layout button: present only while Files is open on an agent row; on while split (1b).
    let ideLayout: Tool
    /// The Changes button: present on an agent row whose folder is a git repository.
    let changes: Tool
    let changesInfo: ChangesInfo?
    let layout: LeoIDELayout
    let filesStep: FilesStep
    let browserStep: BrowserStep

    /// No agent shown, and every panel closed.
    static let none = LeoToolbarToolState(
        hasAgent: false, browserSettingOn: true, filesOpen: false, browserFront: false, editorHasTabs: false, paneShown: false,
        paneExpanded: false)

    init(
        hasAgent: Bool, browserSettingOn: Bool, filesOpen: Bool, browserFront: Bool, editorHasTabs: Bool, paneShown: Bool,
        paneExpanded: Bool, layout: LeoIDELayout = .dock, changes: ChangesInfo? = nil
    ) {
        files = Tool(isPresent: true, isEnabled: hasAgent, isOn: hasAgent && filesOpen)
        browser = Tool(
            isPresent: browserSettingOn, isEnabled: hasAgent && browserSettingOn, isOn: hasAgent && browserSettingOn && browserFront)
        let ideShown = hasAgent && filesOpen
        // 1b's drawer is the agent's full-height column and never collapses.
        let isSplit = ideShown && layout == .split
        agentPane = Tool(isPresent: true, isEnabled: hasAgent && paneShown && !isSplit, isOn: paneShown && paneExpanded)
        ideLayout = Tool(isPresent: ideShown, isEnabled: ideShown, isOn: ideShown && layout == .split)
        self.changes = Tool(isPresent: changes != nil, isEnabled: hasAgent && changes != nil, isOn: hasAgent && changes?.isFront == true)
        changesInfo = changes
        self.layout = layout
        filesStep = filesOpen ? .close : .open
        browserStep = !browserFront ? .open : (editorHasTabs ? .showEditor : .close)
    }

    /// View ▸ Show/Hide Files: ⌥⌘B opens, then focuses, then closes, so "Hide"
    /// only where the item would close the browser.
    static func filesMenuTitle(for step: LeoWorkspaceBrowserModel.BrowseStep) -> String {
        step == .close ? "Hide Files" : "Show Files"
    }

    var browserMenuTitle: String { browser.isOn ? "Hide Agent Browser" : "Show Agent Browser" }
    var ideLayoutMenuTitle: String { layout == .split ? "Move Agent Below Editor" : "Move Agent to the Side" }
    var changesMenuTitle: String { changes.isOn ? "Hide Changes" : "Show Changes" }
    var agentPaneMenuTitle: String { agentPane.isOn ? "Hide Agent Pane" : "Show Agent Pane" }
}
