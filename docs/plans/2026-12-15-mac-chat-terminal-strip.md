# Plan: Mac live terminal strip over the chat

Spec: `docs/specs/2026-12-15-mac-chat-terminal-strip.md`. The spec wins any conflict. Platform: Mac only, plus moving the row filter into LeoKit so both apps share it.

## Decisions (made by the orchestrator, 2026-12-15)

- **D1 IDE case.** In `.dock` and `.split`, `LeoDetailColumnController.applyPlacement` (:149) moves the whole terminal column into the Agent tab, and the chat moves with it. The strip therefore follows the normal rule inside the Agent tab: it shows when that tab is narrower than 801 pt and the chat is replacing the terminal. When the pane is collapsed or showing another tab, the strip is off and polling stops. The spec has been amended to match.
- **D2 Hidden-strip affordance.** The Mac chat has no header. When the strip is hidden, a small trailing "Live" pill takes the strip's place and uses a smaller top inset.
- **D3 Hide scope.** Hiding applies to one agent in one window. It is cleared by clicking "Live" or by switching that agent to its terminal.
- **D4 Colours.** (Revised 2026-12-15) Follow the window's light/dark appearance: dark uses the iOS `TerminalPalette` values, light uses semantic system colours. Ignore the user's Ghostty theme.
- **D5 What's New.** `introducedIn` is the version that will ship the feature, `0.41.5` unless the release says otherwise. Check before merging.

## Commands
- LeoKit: `cd Packages/LeoKit && swift test --filter <Suite> && swiftlint lint --strict`
- iOS package: `cd ios/LeoFeatures && swift test`. iOS build: the simulator `build-for-testing` command in `.github/workflows/leo-ios.yml`.
- Mac targeted tests, run from the repo root:
  ```
  DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer \
  DERIVED_DATA=<existing DerivedData> \
  LOG=<scratch>/t.log \
  LEO_TEST_FILTER=SuiteA,SuiteB \
  .github/scripts/leo/run-unit-tests.sh
  ```
  The script needs GNU `timeout` and `macos/GhosttyKit.xcframework`.
- Mac lint: `cd macos && swiftlint lint --strict`

## Steps

1. **Move the row filter to LeoKit.**
   - Move `ios/LeoFeatures/.../TerminalStripLines.swift` and its tests to `Packages/LeoKit/Sources/LeoKit/Text/` and `Packages/LeoKit/Tests/LeoKitTests/`.
   - Add `import LeoKit` to `ios/Leo/Chat/TerminalStripView.swift` and `StripEmulator.swift`.
   - No new test, since this is a pure move. Verify the LeoKit `TerminalStripLinesTests`, the LeoFeatures tests and the iOS build.
2. **Setting model.** Create `macos/.../Settings/LeoLiveTerminalInChatSetting.swift`:
   - `enum LeoLiveTerminalMode: String, CaseIterable { whenHidden, always, off }`
   - `@MainActor final class LeoLiveTerminalInChatSetting: ObservableObject`, with `@Published mode`
   - Store it under the key `leo.chat.liveTerminalMode`. Publish on write; do not observe UserDefaults.
   - Tests in `LeoLiveTerminalInChatSettingTests`, using `LeoInMemoryDefaults`:
     - a missing, unknown or wrongly typed value reads as `.whenHidden`
     - a written value round-trips
3. **Pure rules.** Create `Chat/LeoChatTerminalStripRule.swift` with:
   - `stripVisible(mode:chatOnScreen:terminalOnScreen:hasSurface:userHidden:)`
   - `offersLiveButton(...)`, true when only `userHidden` is blocking the strip
   - `isAgentColumnOnScreen(placement:isPaneShown:isExpanded:selectedTabID:)`. This is always true in `.classic`; in an IDE layout it needs the pane expanded on `LeoAgentPaneTab.agentID`.

   The caller computes two inputs:
   - `chatOnScreen` is `layout.showsChat`, the column is on screen, and no chat file viewer is open
   - `terminalOnScreen` is `layout.isTerminalVisible` and the column is on screen

   Parameterized tests in `LeoChatTerminalStripRuleTests`:
   - every mode against terminal shown and hidden
   - no surface, user-hidden, and chat off screen
   - columns: classic, dock collapsed, dock on Terminal, dock on Agent, split on Agent
4. **Window session state** in `LeoWindowSession`:
   - `@Published private(set) hiddenStripAgents`, with `setStripHidden(_:for:)`. `choose(.terminal, for:)` clears it.
   - `@Published private(set) isAgentColumnOnScreen`, fed by subscribing to the current `agentPane`.
   - Resubscribe when `agentPane` is rebuilt, which happens when `pluginSurfaces` or `builtInPanes` is set. Use the values the publisher sends, because `@Published` emits before it stores.
   - Tests in `LeoWindowSessionStripTests`:
     - hiding is per agent
     - switching to the terminal clears it
     - dock plus another tab turns the column off, and returning to Agent turns it on
     - all of this survives `builtInPanes` being reassigned
5. **Terminal text accessor.**
   - Add `AttachContentHost.visibleText(for handle:) -> String?`. The Ghostty host returns `surface.cachedVisibleContents.get()`, or nil when the surface is gone or the process has exited.
   - Add `LeoAttachCoordinator.shownHandle(of:in:)` and `shownTerminalText(of:in:)`. `shownHandle` returns the last handle in that window that is non-inactive and shown.
   - Give `LeoWindowSession` two closures, `hasShownTerminal(_:)` and `shownTerminalText(_:)`. Wire them in `LeoRuntime` beside `session.savedTerminals`, capturing `[weak attachCoordinator]`.
   - `hasSurface` refreshes from `LeoSidebarModel.attachLinks`.
   - When a dispatch's terminal is the one showing, the agent's own terminal is not shown, so there is no strip.
   - Extend `FakeAttachContentHost` so tests can set its text. Tests in `LeoAttachCoordinatorTests` cover:
     - text is returned when the agent is attached
     - nil after `.processExited`
     - nil for a different window
     - nil when the agent is hidden in the live pool
     - nil for an unknown identity
6. **Polling feed.** Create `Chat/LeoTerminalStripFeed.swift`:
   - `@MainActor ObservableObject` with `@Published private(set) lines`
   - `init(sleep:)`, with sleep injected so tests never wait
   - `run(agent:read:) async` reads once immediately, then every 500 ms until cancelled
   - Split the text with `omittingEmptySubsequences: false`, then pass it through `TerminalStripLines.rows`

   Tests in `LeoTerminalStripFeedTests`, with no real sleeps:
   - unchanged rows do not publish
   - blank rows inside the text are handled and the status row is dropped
   - switching agents clears the previous agent's lines first
   - cancelling stops the reads
7. **View and mounting.**
   - Create `Chat/LeoChatTerminalStrip.swift` (SwiftUI):
     - a title row with a green dot, "Live" and a hide chevron
     - 5 rows of 11 pt monospaced text, each a fixed height and tail-truncated
     - a constant `static let height`
     - the whole strip is a button labelled "Show Terminal"; the chevron is a separate "Hide Live Terminal" button
     - the D2 "Live" pill
   - Give `LeoChatThreadView` a `topInset`. The strip overlays the chat inside `LeoChatPane`'s ZStack, below the notice banner.
   - `LeoChatLayoutHost` takes the setting as an `@ObservedObject`, passed from `TerminalView.swift:141`. It computes visibility and passes an optional strip value to `LeoChatPane`, defaulting to nil.
   - Poll with `.task(id:)` keyed on the agent and on `isStripVisible && session.isWindowVisible`.
   - Clicking calls `session.choose(.terminal, for:)`.
   - Test in `LeoChatThreadScrollerTests`: the document grows by exactly `topInset`, and a reader pinned to the bottom stays pinned.
8. **Settings and What's New.**
   - `LeoRuntime` owns one setting instance and shares it the same way as `builtInPanes`.
   - Pass it through `LeoSettingsWindowController`, `LeoSettingsDetailView` and `LeoGeneralSettingsView`. Add a Chat-section menu `Picker("Live terminal in chat")` with a footer.
   - Add a `LeoWhatsNewRegistry` card with the spec's text, the `terminal` symbol, and the D5 version.
   - Verify with a Mac build, lint, and `LeoWhatsNewControllerTests`.
9. **Snapshots.** Create `macos/Tests/Leo/LeoChatTerminalStripSnapshots.swift`, gated on `LEO_CHAT_STRIP_SNAPSHOTS`, in light and dark:
   - the strip with 5 lines, with 2 lines, and with over-long lines
   - the strip on top of a 400 pt chat
   - the "Live" pill

   Also update `LeoSettingsSnapshots.general`. Audit every PNG.
10. **Live check (orchestrator).** Use a debug app with an isolated daemon and a scratch agent:
    - narrow window plus chat: the strip shows and updates
    - side by side: hidden in the default mode, shown in Always; Off never shows it
    - clicking the strip focuses the terminal
    - the chevron and the "Live" pill round-trip
    - stopping and restarting the agent hides the strip, then restores it
    - IDE dock and split: the strip shows on a narrow Agent tab and does not poll on other tabs
    - no tmux resize
    - switching agents quickly never shows another agent's lines
11. **Integration gate.**
    - Run the full LeoKit tests and lint, Mac lint, and the LeoFeatures tests.
    - Run the full Mac suite once, under `heavy`, in the background.
    - Get a fresh-context review.
    - Delete any DerivedData created along the way.

**Order:** 1, 2, 3 and 5 are independent. Step 4 needs 3, step 6 needs 1, step 7 needs 2 through 6, and step 8 needs 2. Steps 9 to 11 come last. Commit after each step.

## Risks
- R1: text can be up to about 1 s stale (a 500 ms poll on top of a 500 ms cache). Accepted for v1.
- R2: soft-wrapped lines can come back joined into one truncated row. Cosmetic.
- R3: a reader scrolled up in the chat sees the content shift by the strip's height when it toggles.
- R4: the strip's height must stay constant and never depend on its content. The LazyVStack scroller has hung on layout loops before.
- R5: every Mac file that uses LeoKit needs its own `import LeoKit`.
