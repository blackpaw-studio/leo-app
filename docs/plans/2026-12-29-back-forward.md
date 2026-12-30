# Back / Forward in the Mac sidebar: implementation plan

Spec: `docs/specs/2026-12-29-back-forward.md` (it wins on conflict). Mac only; nothing goes in LeoKit.
Paths are under `macos/Sources/Features/Leo/` unless they start with `App/` or `Tests/`.

## Architecture

Every row that reaches a window's content area already passes one of three funnels, and each knows its window:

1. `LeoAttachCoordinator.onRowShown(window, key)`: agents, dispatches and terminals. It fires only on success, never for a split.
2. `LeoWindowSessionRegistry.showChat(of:in:model:)`: stopped or moved agents, and Open Chat.
3. `LeoWindowTerminals.selectInbox()`: the Inbox. Arrow keys never reach it, because `navigableItems` omits the Inbox.

New files go in `History/` (the project uses synchronized groups, so no pbxproj edit).

```swift
/// Pure value. `entries` = back + current + forward; `position` = back.count.
/// `current` is nil once the current entry is pruned, so Back lands on back.last.
struct LeoNavigationHistory: Equatable, Sendable {
    enum Direction: Sendable { case back, forward }
    static let limit = 50
    let back: [LeoSidebarItemID]; let current: LeoSidebarItemID?; let forward: [LeoSidebarItemID]
    func visiting(_ item: LeoSidebarItemID, passingOverCurrent: Bool = false) -> Self
    func goingBack(to: LeoSidebarItemID) -> Self      // moves only; unchanged if absent
    func goingForward(to: LeoSidebarItemID) -> Self
    func nearest(_: Direction, where: (LeoSidebarItemID) -> Bool) -> LeoSidebarItemID?
    func pruned(where isGone: (LeoSidebarItemID) -> Bool) -> Self   // also merges neighbours
    func replacing(_ old: LeoSidebarItemID, with new: LeoSidebarItemID) -> Self
}

/// Why a show is happening. Task-local, so a Task started by the show inherits it.
enum LeoShowCause: Equatable, Sendable {
    case user, rowStep, automatic
    case history(origin: LeoWindowID, LeoNavigationHistory.Direction)
    @TaskLocal static var current: Self = .user
}

struct LeoHistoryDestination: Equatable { let item: LeoSidebarItemID; let title: String }
struct LeoHistoryButtons: Equatable { let back, forward: LeoHistoryDestination? }

/// One per window, owned by LeoWindowSession.
@MainActor final class LeoWindowHistory: ObservableObject {
    @Published private(set) var buttons: LeoHistoryButtons      // assigned only when different
    init(window: LeoWindowID, now: @escaping () -> ContinuousClock.Instant = { .now })
    var title: (LeoSidebarItemID) -> String?                    // nil = can't be shown now
    func didShow(_ item: LeoSidebarItemID?, cause: LeoShowCause) // nil = start screen
    func prune(where isGone: (LeoSidebarItemID) -> Bool)
    func replace(_ old: LeoSidebarItemID, with new: LeoSidebarItemID)
    func refresh()
}

/// The one action behind the buttons, menu and shortcuts.
@MainActor enum LeoHistoryCommands {
    @discardableResult static func go(_: LeoNavigationHistory.Direction, history: LeoWindowHistory,
        model: LeoSidebarModel, terminals: LeoWindowTerminals, from: LeoWindowID) -> Bool
}
```

## Decisions

1. **Recording happens at the three funnels, not at the callers.** The default cause is `.user`, so a future show path records without opting in. Only four places set another cause: ⌃Tab, Back/Forward, `reportShownRow` and launch restore.
2. **Back never records itself, because it is fenced by cause.** `go` runs the row click inside `LeoShowCause.$current.withValue(.history(…))`.
   - The `Task`s in `attachRequested`, `dispatchAttachRequested` and `showRequested` inherit it, however late they finish. I checked this with a small Swift program: a `Task` started in synchronous `withValue` still saw the value after a sleep.
   - The position moves only when the show lands. A failed or cancelled attach changes nothing and leaves no flag to clear.
   - Focus reports go to `receiveAttachLinks`, which never touches history.
3. **⌃Tab needs no timer.** A `.rowStep` show stamps `now()`. The next user or step show passes `passingOverCurrent: true` if less than `passOver = .seconds(1)` has elapsed. Stepping back onto the previous entry restores it unstamped, so a settled row is never lost.
4. **The window that shows the row owns the event.** `onRowShown` carries `handle.windowID`.
   - On a click, the window brought forward gets the visit. That is normally a no-op because the row is already shown there. The clicked window records nothing.
   - On Back/Forward, `didShow` moves the position only if `origin == window`, so neither history changes.
5. **Availability, pruning and cost**
   - `title(item)` returns nil for an offline host, a missing row, a non-selectable dispatch or an unlisted terminal. `nearest` skips those entries and whatever is already `shown`. They stay in the history.
   - Pruning extends `LeoRuntime.prunePanes(for:)`, which already acts only on a successful connected list. Agent entries only: dispatch entries are never pruned from a snapshot (a restarted daemon lists agents before its dispatch baseline), just skipped while unlisted. Terminals prune through `rowRemoved` and carry over through `rowReplaced`. Pruning also clears `shown` if that item is gone.
   - `refresh()` runs after each snapshot. It does two short scans that stop at the first hit, looks in that host's rows only, and publishes only on change.
   - `LeoSidebarView` holds the history as a plain `let`. Only the small `LeoHistoryButtonsView` observes it, so a change never redraws the list.

## Paths

| Path | Reaches | Records |
|---|---|---|
| Row click, Return, search Return, tile/chip/focus click | `rowClicked` → attach or `focusExisting` → 1; stopped → 2 | yes |
| ⌘1–9 | `LeoRowCommands.perform` → 1 or 2 | yes |
| ⌃Tab, ⌃⇧Tab, `goto_tab` next/previous | same | yes, `.rowStep` |
| Dispatch row or dispatch popover (`dispatchClicked`) | 1 | yes; a dispatch viewed in its caller's pane records the parent |
| ⌘O Choose Agent, start screen, spawn from palette | `LeoNewSurfaceRouter` → `attach` → 1 | yes |
| Plain shell from the start screen palette | `openPlainShell(.placeholder(nil))` | yes, **needs a fix**: it reports only `.content` today |
| ⌘T, terminal row click, Split on a terminal row | 1 | yes |
| New Agent sheets, Agents ▸ Attach, Open in New Window, ⌘-click | `requestAttach` → 1 | yes, in the window that shows it |
| "Start <name>?" accepted, attaches later | 1 | yes, in the new window |
| Jump to Next, notification, toast, menu bar, first-run agent, Browse Files | 1 | yes, on success only |
| Chat banner or toast, Inbox ▸ Open Chat | 2 | yes |
| Inbox ▸ Go to Agent | 1 or 2 | yes |
| Inbox row click, toast "+N more" | 3 | yes |
| Back / Forward | 1, 2 or 3 | moves the position only |
| Arrow keys, list selection writes | `LeoSidebarSelection.select` | no |
| Focus reports, `reapplyFocusedRow` | `receiveAttachLinks` | no |
| Agent gone, dispatch falls back to its parent | model selection only | no; agent entry pruned, dispatch entry skipped |
| Shown row closed, neighbour takes over | `reportShownRow` → 1 | no, `.automatic` |
| Launch restore | `restoreTerminalRows` | no, `.automatic` |
| Reconnect (`reattachInPlace`), split panes, exited-pane refill from the picker | none | no |
| Pane dragged to another window | `.moved` | no; a terminal leaves the old window's history |

## Steps

**Setup.** This worktree has no `GhosttyKit.xcframework` or `macos/build`. From the repo root:

```
export DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer
heavy zig build -Demit-xcframework=true -Demit-macos-app=false
```

**`T <Suite>`** below means, from `macos/`: `xcodebuild build-for-testing`, then `test-without-building -only-testing:GhosttyTests/<Suite>`. Both take `-project Ghostty.xcodeproj -scheme Ghostty -destination 'platform=macOS,arch=arm64' -derivedDataPath build/DD`. The build also takes `-packageAuthorizationProvider netrc -skipMacroValidation CODE_SIGNING_ALLOWED=NO`.

1. **History value type**
   - Files: `History/LeoNavigationHistory.swift`, `Tests/Leo/History/LeoNavigationHistoryTests.swift`.
   - Failing tests, one each: a visit appends; revisiting the current entry changes nothing; a visit after Back drops forward; Back then Forward keeps every entry, including skipped ones; the cap keeps the newest 50; prune merges neighbours; pruning the current entry makes Back land on the one before it; passing over replaces the current entry; passing back onto the previous entry leaves one copy.
   - Verify: `T LeoNavigationHistoryTests`.

2. **Per-window recorder**
   - Files: `History/LeoShowCause.swift`, `History/LeoWindowHistory.swift`, `Tests/Leo/History/LeoWindowHistoryTests.swift` (injected `now`, no sleeps).
   - Failing tests: steps under 1 s keep only the last row; a step held for 1 s is kept; A → step B → step A → click C keeps A; `.automatic` adds nothing; showing what is shown adds nothing; `.history` from another window changes nothing; an unavailable entry is skipped and returns when available; a `refresh()` with no change publishes nothing; a pruned agent respawned under the same name records again.
   - Verify: `T LeoWindowHistoryTests`.

3. **Wire the funnels**
   - `Sidebar/LeoWindowSession.swift`: the session owns `history`. Extend the `rowRemoved` and `rowReplaced` closures, call `didShow` in `showChat`, and add `registry.rowShown(_:_:)`, which activates the pane and then calls `didShow(_, cause: .current)`.
   - `Sidebar/LeoTerminalRows.swift`: `inboxShown` callback, called by `selectInbox`.
   - `Sidebar/LeoSidebarSelection.swift`: `LeoSidebarItemID.init?(_ key: LeoRowKey)`; the start screen maps to nil.
   - `Attach/LeoAttachCoordinator.swift`: wrap `reportShownRow` in `.automatic`; `openPlainShell` also reports for `.placeholder(surfaceID: nil)`.
   - `LeoRuntime.swift`: `onRowShown` calls `registry.rowShown`; `restoreTerminalRows` reports `.automatic`; set `history.title` in `makeWindowSession`; prune in `prunePanes`; refresh every session in `snapshotLanded`.
   - `Integration/LeoRuntime+Machines.swift`: refresh at the end of `machinesChanged`.
   - Failing tests in `Tests/Leo/History/LeoHistoryRecordingTests.swift` (real registry, model and coordinator over `FakeAttachContentHost`): arrowing adds nothing; a click records; a failed attach records nothing; a focus report adds nothing; closing the shown terminal adds nothing; a start-screen shell records; two windows keep separate histories; clicking an agent shown in window B leaves A's history alone.
   - Verify: `T LeoHistoryRecordingTests`, `T LeoAttachCoordinatorTests`, `T LeoAttachLinkTests`, `T LeoInboxSelectionTests`.

4. **The action and ⌃Tab**
   - `History/LeoHistoryCommands.swift`: take the target from `buttons`, call `model.reveal` for an agent or a dispatch's parent, then run `LeoRowCommands.go` under the `.history` cause.
   - `Integration/LeoRowCommands.swift`: make `go(to:…)` internal; run `.next` and `.previous` under `.rowStep`.
   - Failing tests in `LeoHistoryCommandsTests.swift`: a Back whose attach is held open and finishes late does not record itself or drop forward; a cancelled attach leaves the position alone; Back expands a collapsed section; Back to a stopped agent requests its chat; Back to an agent shown in another window focuses it and changes neither history; Back to the Inbox shows it. Hold the attach open with the fake host's replace confirmation, or a gated `dispatchAccess`.
   - Verify: `T LeoHistoryCommandsTests`, `T LeoRowCommandsTests`.

5. **Header buttons**
   - `History/LeoHistoryButtonsView.swift`: `chevron.left` and `chevron.right`, `.borderless`. Help and accessibility label are "Back to olympus (⌃⌘[)", or "Back (⌃⌘[)" when disabled.
   - `Sidebar/LeoSidebarHeader.swift`: the accessory gets `.fixedSize()` and `.layoutPriority(1)`, so the title truncates first. Add parts `.back`, `.forward` and `.newAgent`.
   - `Sidebar/LeoSidebarView.swift`: `history: LeoWindowHistory? = nil` (nil hides the buttons, like `inbox`). `Sidebar/LeoSidebarSplit.swift` passes `session.history`.
   - Failing test in `LeoSidebarHeaderLayoutTests`: at `LeoSidebarSplitMetrics.minimumWidth`, the title and all three buttons are inside the sidebar, in order, without overlap.
   - Verify: `T LeoSidebarHeaderLayoutTests`.

6. **Menu and shortcuts**
   - `App/MainMenu.xib`: **Back** and **Forward** in Window, after Select Row and before Jump to Next, with ⌃⌘[ and ⌃⌘] and two outlets.
   - `App/AppDelegate.swift`: the outlets, and a sync call beside `LeoRowMenuShortcuts.sync`.
   - `History/LeoHistoryMenu.swift`: `sync` using `registerFixedShortcut` with `kVK_ANSI_LeftBracket` and `kVK_ANSI_RightBracket`; the `TerminalController` actions; `validateLeoHistoryMenuItem`, which reads `session.history.buttons`.
   - `../Terminal/TerminalController.swift`: call the validator in `validateMenuItem`.
   - Failing tests in `LeoHistoryMenuTests.swift`: the xib has both items with those keys; no other item uses them; each is enabled exactly when its button is; with a config that binds ⌃⌘[, a focused surface still runs Back.
   - Verify: `T LeoHistoryMenuTests`, `T LeoRowMenuTests`, `T LeoMenuCommandsTests`.

7. **What's New**
   - `WhatsNew/LeoWhatsNewRegistry.swift`: card `back-forward`, `introducedIn` 0.41.16 (latest tag is 0.41.15; recheck at release), no action.
   - Failing test: `LeoWhatsNewBackForwardTests`, modelled on `LeoWhatsNewDispatchHoverTests`. Verify with `T`.

8. **Merge gate.** Run `swiftlint lint --strict`, the full `GhosttyTests` suite once (serially, under `heavy`), the live check, then a fresh-context review. Commit after each step.

## Live check (scratch build)

Use a scratch daemon with stub agents `bf-a`, `bf-b`, `bf-c` and a stopped `bf-stopped`. Give the app its own bundle id and set `HOME`, `CFFIXED_USER_HOME` and `TMUX_TMPDIR`. Never reuse a real agent's name: an attach's login shell resets `HOME` and looks in production. Take a screenshot to confirm focus before sending any key.

1. Click a, b, c. ⌃⌘[ twice shows a; ⌃⌘] shows b. The tooltips name the right agents.
2. Repeat step 1's keys with focus in the terminal, the chat composer, the editor and the browser pane. Nothing is typed into the terminal, and the web page does not navigate.
3. At the oldest entry, press ⌃⌘[ with the terminal focused. Nothing reaches the terminal (⌃[ is Escape).
4. Hide the sidebar. The shortcuts and the Window menu still work, and the menu dims at each end.
5. Sidebar at 200 pt: the title and three buttons are clear of each other. Check light and dark.
6. Two windows: the histories differ. Back in window 1 to an agent shown in window 2 brings window 2 forward, and both button states are unchanged.
7. ⌃Tab quickly across three rows and stop: Back returns to the starting row.
8. Collapse b's section, then go Back to b: it opens. Back to `bf-stopped` opens its chat. Back to the Inbox works.
9. Stop the scratch daemon: its agents are skipped. Restart it: they are reachable again. Delete one: it is gone.

Quit by pid, then delete the scratch app, its defaults domain and the scratch directory.

## Risks

- **An entry can block Back.** While another window shows the nearest entry, Back in this window keeps bringing that window forward and cannot pass it. The spec asks for this.
- **Agent selection is app-wide.** Selecting an agent in one window can change the chat another window shows. History keeps what each window deliberately showed.
- **A lost cause.** If a show path later hops through `DispatchQueue.async`, Back would record itself. The late-attach test in step 4 guards today's paths.
- **`openPlainShell` fix.** The start-screen shell's editor and browser pane will now follow its row, as ⌘T already does.
- **User bindings.** A user's own ⌃⌘[ or ⌃⌘] binding never runs in a focused terminal: Back and Forward keep those keys, dimmed or not. Without that, a dimmed item let ⌃⌘[ reach the terminal as Escape (found in the live check).
- **Stale terminal names.** A tooltip for a retitled terminal updates at the next snapshot or navigation.

## Decided: the starting row

The row a window opens on (launch restore, or a neighbour that takes over when a
terminal closes) adds no step by itself. When a deliberate show replaces it, it is
recorded first, so the first Back returns to it. Do this in `didShow` with one extra
`visiting(shown)`, and test it in step 2: restored A, click B, Back goes to A;
restored A alone leaves Back dimmed; a neighbour that took over is recorded the same
way. A closed or deleted `shown` row is never recorded.
