import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

struct LeoMenuCommandsTests {
    /// B-283: Set Environments sits right after Set Template in the Agent menu.
    @Test func setEnvironmentsFollowsSetTemplate() throws {
        let identifiers = try LeoMenuXib.siblingIdentifiers(of: LeoAgentsMenuController.setTemplateItemIdentifier.rawValue)
        let index = try #require(identifiers.firstIndex(of: LeoAgentsMenuController.setTemplateItemIdentifier.rawValue))
        #expect(identifiers.dropFirst(index + 1).first == LeoAgentsMenuController.setEnvironmentsItemIdentifier.rawValue)
    }

    /// B-324: Move To, Copy To and Duplicate… follow Switch to in the Agent menu, each with its own shortcut.
    @Test func moveCopyAndDuplicateSitInTheAgentMenuWithShortcuts() throws {
        let identifiers = try LeoMenuXib.siblingIdentifiers(of: LeoAgentsMenuController.moveToItemIdentifier.rawValue)
        let move = try #require(identifiers.firstIndex(of: LeoAgentsMenuController.moveToItemIdentifier.rawValue))
        #expect(identifiers[move - 1] == LeoAgentsMenuController.switchEnvironmentItemIdentifier.rawValue)
        #expect(identifiers[move + 1] == LeoAgentsMenuController.copyToItemIdentifier.rawValue)
        let shortcuts = try LeoMenuXib.shortcuts()
        #expect(shortcuts.first { $0.title == "Move To" }?.shortcut == "⌃⇧⌘m")
        #expect(shortcuts.first { $0.title == "Copy To" }?.shortcut == "⌃⇧⌘c")
        let duplicate = try #require(shortcuts.first { $0.action == "duplicateSelectedLeoAgent:" })
        #expect(duplicate.shortcut == "⌃⌘d")
        #expect(duplicate.title == "Duplicate…")
    }

    /// B-324: AppKit enables a submenu parent that has no action whatever its
    /// `isEnabled`, so Move To and Copy To carry an action the window validates.
    @Test func theMoveAndCopyParentsHaveActionsToValidate() throws {
        #expect(try LeoMenuXib.titles(forAction: "moveSelectedLeoAgent:") == ["Move To"])
        #expect(try LeoMenuXib.titles(forAction: "copySelectedLeoAgent:") == ["Copy To"])
    }

    /// B-324: a daemon without `agent_move` can't move, copy or duplicate, so those
    /// items go away for its agents; a daemon that has it keeps them.
    @Test func aDaemonWithoutAgentMoveHasNoMoveItems() {
        let availability = LeoRowActionAvailability(status: .running, isPending: false)
        let without = LeoMenuCommands.AgentContext(hasLeoSession: true, availability: availability, movesSupported: false)
        #expect(!LeoMenuCommands.canMove(without) && !LeoMenuCommands.canCopy(without) && !LeoMenuCommands.canDuplicate(without))
        #expect(!LeoMenuCommands.showsMoveItems(without))
        let with = LeoMenuCommands.AgentContext(hasLeoSession: true, availability: availability, movesSupported: true)
        #expect(LeoMenuCommands.showsMoveItems(with))
        let nothingSelected = LeoMenuCommands.AgentContext(hasLeoSession: true, availability: nil)
        #expect(LeoMenuCommands.showsMoveItems(nothingSelected), "with no row there is no daemon to blame; the items stay, disabled")
    }

    /// B-329: AppKit enables a submenu parent that has no action whatever its
    /// `isEnabled`, so Set Template carries an action the window validates.
    @Test func theSetTemplateParentHasAnActionToValidate() throws {
        #expect(try LeoMenuXib.titles(forAction: "setTemplateForSelectedLeoAgent:") == ["Set Template"])
    }

    /// B-335: same AppKit quirk as B-329 for the two environment submenu parents.
    @Test func theSetEnvironmentsAndSwitchParentsHaveActionsToValidate() throws {
        #expect(try LeoMenuXib.titles(forAction: "setEnvironmentsForSelectedLeoAgent:") == ["Set Environments"])
        #expect(try LeoMenuXib.titles(forAction: "switchEnvironmentForSelectedLeoAgent:") == ["Switch to"])
    }

    @Test func environmentParentsAreDisabledForAPendingRowLikeSetTemplate() {
        let pending = LeoMenuCommands.AgentContext(hasLeoSession: true, availability: LeoRowActionAvailability(status: .running, isPending: true))
        #expect(!LeoMenuCommands.canSetEnvironments(pending) && !LeoMenuCommands.canSwitchEnvironment(pending))
        let live = LeoMenuCommands.AgentContext(hasLeoSession: true, availability: LeoRowActionAvailability(status: .running, isPending: false))
        #expect(LeoMenuCommands.canSetEnvironments(live) && LeoMenuCommands.canSwitchEnvironment(live))
        let none = LeoMenuCommands.AgentContext(hasLeoSession: true, availability: nil)
        #expect(!LeoMenuCommands.canSetEnvironments(none) && !LeoMenuCommands.canSwitchEnvironment(none))
    }

    @Test @MainActor func setTemplateItemIsFoundByIdentifierNotTitle() {
        let item = NSMenuItem(title: "Set Template", action: nil, keyEquivalent: "")
        item.identifier = LeoAgentsMenuController.setTemplateItemIdentifier
        let menu = NSMenu()
        menu.addItem(item)

        // Renaming/localizing the title must not break the lookup.
        item.title = "Définir le modèle"

        let found = menu.items.first(where: { $0.identifier == LeoAgentsMenuController.setTemplateItemIdentifier })
        #expect(found === item)
    }

    @Test func sidebarToggleTitleFlipsWithVisibility() {
        #expect(LeoMenuCommands.sidebarToggleTitle(hasLeoSession: true, isSidebarVisible: true) == "Hide Agents Sidebar")
        #expect(LeoMenuCommands.sidebarToggleTitle(hasLeoSession: true, isSidebarVisible: false) == "Show Agents Sidebar")
    }

    @Test func sidebarToggleTitleFallsBackAndDisablesWithoutSession() {
        #expect(LeoMenuCommands.sidebarToggleTitle(hasLeoSession: false, isSidebarVisible: true) == "Show Agents Sidebar")
        #expect(!LeoMenuCommands.canToggleSidebar(hasLeoSession: false))
        #expect(LeoMenuCommands.canToggleSidebar(hasLeoSession: true))
    }

    /// D-059: Show Agents Sidebar is disabled (so ⌘⇧L beeps) while
    /// showing it would take the terminal under its floor; Hide never is.
    @Test func showingTheSidebarIsDisabledWhereItWouldSqueezeTheTerminal() {
        #expect(!LeoMenuCommands.canToggleSidebar(hasLeoSession: true, isSidebarVisible: false, showingSqueezesTerminal: true))
        #expect(LeoMenuCommands.canToggleSidebar(hasLeoSession: true, isSidebarVisible: false, showingSqueezesTerminal: false))
        #expect(LeoMenuCommands.canToggleSidebar(hasLeoSession: true, isSidebarVisible: true, showingSqueezesTerminal: true))
        #expect(!LeoMenuCommands.canToggleSidebar(hasLeoSession: false, isSidebarVisible: true, showingSqueezesTerminal: false))
    }

    /// B-398: the toolbar button and the menu item read one state, so the
    /// title and the enabled flag can't drift apart.
    @Test func sidebarToggleStateMatchesTheMenu() {
        let visible = LeoMenuCommands.sidebarToggle(hasLeoSession: true, isSidebarVisible: true, showingSqueezesTerminal: true)
        #expect(visible.title == "Hide Agents Sidebar" && visible.isEnabled, "Hide is never gated")
        let hidden = LeoMenuCommands.sidebarToggle(hasLeoSession: true, isSidebarVisible: false, showingSqueezesTerminal: false)
        #expect(hidden.title == "Show Agents Sidebar" && hidden.isEnabled)
        let squeezed = LeoMenuCommands.sidebarToggle(hasLeoSession: true, isSidebarVisible: false, showingSqueezesTerminal: true)
        #expect(squeezed.title == "Show Agents Sidebar" && !squeezed.isEnabled)
        let none = LeoMenuCommands.sidebarToggle(hasLeoSession: false, isSidebarVisible: true, showingSqueezesTerminal: false)
        #expect(none.title == "Show Agents Sidebar" && !none.isEnabled)
    }

    @Test func createAgentRequiresLeoSession() {
        #expect(LeoMenuCommands.canCreateAgent(hasLeoSession: true))
        #expect(!LeoMenuCommands.canCreateAgent(hasLeoSession: false))
    }

    /// B-324: Move To, Copy To and Duplicate follow the same availability as the row menu.
    @Test func moveCopyAndDuplicateFollowTheRowAvailability() {
        let live = LeoMenuCommands.AgentContext(hasLeoSession: true, availability: LeoRowActionAvailability(status: .running, isPending: false))
        #expect(LeoMenuCommands.canMove(live) && LeoMenuCommands.canCopy(live) && LeoMenuCommands.canDuplicate(live))
        let noSession = LeoMenuCommands.AgentContext(hasLeoSession: false, availability: LeoRowActionAvailability(status: .running, isPending: false))
        #expect(!LeoMenuCommands.canMove(noSession) && !LeoMenuCommands.canCopy(noSession) && !LeoMenuCommands.canDuplicate(noSession))
        let moved = LeoMenuCommands.AgentContext(hasLeoSession: true, availability: LeoRowActionAvailability(status: .stopped, isPending: false, movedTo: "nas"))
        #expect(!LeoMenuCommands.canMove(moved) && !LeoMenuCommands.canCopy(moved) && !LeoMenuCommands.canDuplicate(moved))
        let none = LeoMenuCommands.AgentContext(hasLeoSession: true, availability: nil)
        #expect(!LeoMenuCommands.canMove(none) && !LeoMenuCommands.canCopy(none) && !LeoMenuCommands.canDuplicate(none))
    }

    @Test func agentCommandsDisabledWithoutLeoSession() {
        let availability = LeoRowActionAvailability(status: .running, isPending: false)
        let context = LeoMenuCommands.AgentContext(hasLeoSession: false, availability: availability)
        #expect(!LeoMenuCommands.canAttach(context))
        #expect(!LeoMenuCommands.canStart(context))
        #expect(!LeoMenuCommands.canStop(context))
        #expect(!LeoMenuCommands.canRestart(context))
        #expect(!LeoMenuCommands.canSetTemplate(context))
        #expect(!LeoMenuCommands.canRename(context))
        #expect(!LeoMenuCommands.canViewLogs(context))
        #expect(!LeoMenuCommands.canDelete(context))
    }

    @Test func agentCommandsDisabledWithoutSelection() {
        let context = LeoMenuCommands.AgentContext(hasLeoSession: true, availability: nil)
        #expect(!LeoMenuCommands.canAttach(context))
        #expect(!LeoMenuCommands.canStart(context))
        #expect(!LeoMenuCommands.canStop(context))
        #expect(!LeoMenuCommands.canRestart(context))
        #expect(!LeoMenuCommands.canSetTemplate(context))
        #expect(!LeoMenuCommands.canRename(context))
        #expect(!LeoMenuCommands.canViewLogs(context))
        #expect(!LeoMenuCommands.canDelete(context))
    }

    struct AgentAvailabilityCase: Sendable {
        let status: LeoAgentStatus
        let pending: Bool
        let start: Bool
        let stop: Bool
        let restart: Bool
        let setTemplate: Bool
        let rename: Bool
        let delete: Bool
        let attach: Bool
        let logs: Bool
    }

    @Test(arguments: [
        AgentAvailabilityCase(
            status: .stopped, pending: false, start: true, stop: false, restart: false,
            setTemplate: true, rename: true, delete: true, attach: true, logs: true
        ),
        AgentAvailabilityCase(
            status: .running, pending: false, start: false, stop: true, restart: true,
            setTemplate: true, rename: true, delete: true, attach: true, logs: true
        ),
        AgentAvailabilityCase(
            status: .starting, pending: false, start: false, stop: false, restart: false,
            setTemplate: false, rename: false, delete: false, attach: true, logs: true
        ),
        AgentAvailabilityCase(
            status: .running, pending: true, start: false, stop: false, restart: false,
            setTemplate: false, rename: false, delete: false, attach: false, logs: false
        )
    ]) func agentCommandsFollowRowAvailability(scenario testCase: AgentAvailabilityCase) {
        let context = LeoMenuCommands.AgentContext(
            hasLeoSession: true,
            availability: LeoRowActionAvailability(status: testCase.status, isPending: testCase.pending)
        )
        #expect(LeoMenuCommands.canStart(context) == testCase.start)
        #expect(LeoMenuCommands.canStop(context) == testCase.stop)
        #expect(LeoMenuCommands.canRestart(context) == testCase.restart)
        #expect(LeoMenuCommands.canSetTemplate(context) == testCase.setTemplate)
        #expect(LeoMenuCommands.canRename(context) == testCase.rename)
        #expect(LeoMenuCommands.canDelete(context) == testCase.delete)
        #expect(LeoMenuCommands.canAttach(context) == testCase.attach)
        #expect(LeoMenuCommands.canViewLogs(context) == testCase.logs)
    }

    /// B-278: the preview commands each have one menu item on a shortcut
    /// nothing else in the xib uses (Ghostty's runtime defaults bind ⌘0,
    /// not ⌥⌘0).
    @Test func previewShortcutsUnique() throws {
        let xib = try LeoMenuXib.shortcuts()
        let expected = [
            ("toggleLeoEditorRawPresentation:", "⌥⌘u"), ("toggleLeoEditorImageZoom:", "⌥⌘0"), ("revealLeoEditorFile:", "⌥⇧⌘r"),
        ]
        for (action, shortcut) in expected {
            #expect(xib.filter { $0.shortcut == shortcut }.map(\.action) == [action], "\(shortcut) belongs to \(action) alone")
            #expect(xib.filter { $0.action == action }.count == 1)
        }
    }

    @Test func revealReadsByHost() {
        #expect(LeoEditorPresentation.revealTitle(for: .local) == "Show in Finder")
        #expect(LeoEditorPresentation.revealTitle(for: .remote("work")) == "Download")
    }

    /// B-262: the control verbs each have one Agents menu item on a ⌃⌘
    /// combination nothing else in the xib uses.
    @Test func controlShortcutsAreBoundOnceAndUnique() throws {
        let xib = try LeoMenuXib.shortcuts()
        let expected = [
            ("messageSelectedLeoAgent:", "⌃⌘m"), ("interruptSelectedLeoAgent:", "⌃⌘."),
            ("compactSelectedLeoAgent:", "⌃⌘k"), ("clearSelectedLeoAgent:", "⌃⇧⌘k"),
        ]
        for (action, shortcut) in expected {
            #expect(xib.filter { $0.shortcut == shortcut }.map(\.action) == [action], "\(shortcut) belongs to \(action) alone")
            #expect(xib.filter { $0.action == action }.count == 1)
        }
    }

    /// B-409: the Browser menu sits between History and Agents with Open in
    /// Default Browser (⌥⌘O), Copy URL (⇧⌘C) and Clear Site Data for This
    /// Agent… (⇧⌘⌫), each shortcut held by that item alone.
    @Test func browserMenuSitsBetweenHistoryAndAgentsWithItsShortcuts() throws {
        let document = try XMLDocument(contentsOf: LeoMenuXib.xibURL)
        let topLevel = try document.nodes(forXPath: "//menu[@systemMenu='main']/items/menuItem")
            .compactMap { ($0 as? XMLElement)?.attribute(forName: "title")?.stringValue }
        let browser = try #require(topLevel.firstIndex(of: "Browser"))
        #expect(topLevel[browser - 1] == "History")
        #expect(topLevel[browser + 1] == "Agents")
        let items = try document.nodes(forXPath: "//menu[@title='Browser']/items/menuItem")
            .compactMap { ($0 as? XMLElement)?.attribute(forName: "title")?.stringValue ?? "" }
        #expect(items == ["Open Location", "Open in Default Browser", "Copy URL", "", "Clear Site Data for This Agent…"])

        let xib = try LeoMenuXib.shortcuts()
        let expected = [
            ("focusAddressBar:", "⌘l"), ("openInDefaultBrowser:", "⌥⌘o"), ("copyBrowserURL:", "⇧⌘c"), ("clearAgentSiteData:", "⇧⌘⌫"),
        ]
        for (action, shortcut) in expected {
            #expect(xib.filter { $0.shortcut == shortcut }.map(\.action) == [action], "\(shortcut) belongs to \(action) alone")
            #expect(xib.filter { $0.action == action }.count == 1)
        }
    }

    // MARK: View ▸ Previous Image / Next Image (B-441)

    /// The items step exactly where the arrow keys do: the full-window viewer,
    /// on an image with a place in its message's gallery and one to go to, and
    /// not while a field holds the caret.
    @Test(arguments: [
        // (isFullWindow, index, count, isFieldEditor, previous, next)
        (true, 0, 3, false, false, true),
        (true, 1, 3, false, true, true),
        (true, 2, 3, false, true, false),
        (false, 1, 3, false, false, false),
        (true, 1, 3, true, false, false),
        (true, 0, 1, false, false, false),
    ])
    func imageMenuItemsEnableOnlyWhereTheArrowsStep(
        isFullWindow: Bool, index: Int, count: Int, isFieldEditor: Bool, previous: Bool, next: Bool
    ) {
        let position = LeoChatViewerModel.GalleryPosition(index: index, count: count)
        #expect(LeoMenuCommands.canStepImage(-1, isFullWindow: isFullWindow, position: position, isFieldEditor: isFieldEditor) == previous)
        #expect(LeoMenuCommands.canStepImage(1, isFullWindow: isFullWindow, position: position, isFieldEditor: isFieldEditor) == next)
    }

    @Test func imageMenuItemsAreDisabledForAFileOpenedAlone() {
        #expect(!LeoMenuCommands.canStepImage(-1, isFullWindow: true, position: nil, isFieldEditor: false))
        #expect(!LeoMenuCommands.canStepImage(1, isFullWindow: true, position: nil, isFieldEditor: false))
    }

    @Test func theViewMenuHasPreviousAndNextImageOnTheBareArrows() throws {
        let shortcuts = try LeoMenuXib.shortcuts()
        let previous = try #require(shortcuts.first { $0.action == "showPreviousLeoChatImage:" })
        let next = try #require(shortcuts.first { $0.action == "showNextLeoChatImage:" })
        #expect(previous.title == "Previous Image" && previous.shortcut == "\u{F702}")
        #expect(next.title == "Next Image" && next.shortcut == "\u{F703}")
    }

    // MARK: View ▸ Dock Focused Pane Right / Below (B-439)

    /// Enabled only while Browser or Files has focus: the terminal, chat or
    /// sidebar has no pane to move.
    @Test(arguments: [LeoDockPane?.none, .browser, .files])
    func dockItemsEnableOnlyForAFocusedBrowserOrFilesPane(focused: LeoDockPane?) {
        for edge in LeoDockEdge.allCases {
            let item = LeoMenuCommands.dockFocusedPaneItem(edge, focused: focused, layout: LeoPaneDockLayout())
            #expect(item.isEnabled == (focused != nil))
        }
    }

    /// The IDE layouts own where Files sits (the outline beside the editor), so
    /// there is no edge to dock it to; the items disable, whatever has focus.
    @Test(arguments: [LeoIDEPlacement.dock, .split], [LeoDockPane.browser, .files])
    func dockItemsAreDisabledInTheIDEPlacements(placement: LeoIDEPlacement, focused: LeoDockPane) {
        for edge in LeoDockEdge.allCases {
            let item = LeoMenuCommands.dockFocusedPaneItem(edge, focused: focused, layout: LeoPaneDockLayout(), placement: placement)
            #expect(!item.isEnabled)
        }
        let classic = LeoMenuCommands.dockFocusedPaneItem(.right, focused: focused, layout: LeoPaneDockLayout(), placement: .classic)
        #expect(classic.isEnabled)
    }

    @Test func dockItemChecksThePanesCurrentEdge() {
        let layout = LeoPaneDockLayout().moving(.browser, to: .below)

        #expect(LeoMenuCommands.dockFocusedPaneItem(.below, focused: .browser, layout: layout).isChecked)
        #expect(!LeoMenuCommands.dockFocusedPaneItem(.right, focused: .browser, layout: layout).isChecked)
        #expect(LeoMenuCommands.dockFocusedPaneItem(.right, focused: .files, layout: layout).isChecked)
        #expect(!LeoMenuCommands.dockFocusedPaneItem(.below, focused: .files, layout: layout).isChecked)
        #expect(!LeoMenuCommands.dockFocusedPaneItem(.right, focused: nil, layout: layout).isChecked)
    }

    @Test func theViewMenuHasDockFocusedPaneOnControlOptionCommandArrows() throws {
        let shortcuts = try LeoMenuXib.shortcuts()
        let right = try #require(shortcuts.first { $0.action == "dockFocusedLeoPaneRight:" })
        let below = try #require(shortcuts.first { $0.action == "dockFocusedLeoPaneBelow:" })
        #expect(right.title == "Dock Focused Pane Right" && right.shortcut == "⌃⌥⌘\u{F703}")
        #expect(below.title == "Dock Focused Pane Below" && below.shortcut == "⌃⌥⌘\u{F701}")
        let viewMenu = try XMLDocument(contentsOf: LeoMenuXib.xibURL)
            .nodes(forXPath: "//items[menuItem/@id='Leo-PaneDock-Right']/menuItem/@id").compactMap(\.stringValue)
        #expect(viewMenu.contains("Leo-ChatImage-Next"), "in the View menu, with the other View items")
        #expect(viewMenu.contains("Leo-PaneDock-Below"))
    }

    /// No other Leo or Ghostty menu item sits on ⌃⌥⌘→ or ⌃⌥⌘↓ (the
    /// arrows' neighbours, ⌃⌥ and ⌃⌘ arrows, are Ghostty's split moves).
    @Test func noOtherMenuItemSharesTheDockShortcuts() throws {
        let xib = try LeoMenuXib.shortcuts()
        for (action, shortcut) in [("dockFocusedLeoPaneRight:", "⌃⌥⌘\u{F703}"), ("dockFocusedLeoPaneBelow:", "⌃⌥⌘\u{F701}")] {
            #expect(xib.filter { $0.shortcut == shortcut }.map(\.action) == [action], "\(shortcut) belongs to \(action) alone")
            #expect(xib.filter { $0.action == action }.count == 1)
        }
    }
}
