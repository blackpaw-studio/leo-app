# Mac: live terminal strip over the chat

**Status:** draft, awaiting Evan's approval (2026-12-15)
**Platforms:** Mac only. iOS already has this strip (`ios/Leo/Chat/TerminalStripView.swift`). The one shared piece, the row filter, moves to LeoKit so both apps use the same code.

## Goal

When the Mac chat covers an agent's terminal, show a small read-only preview of what the terminal is doing at the top of the chat, the same as the iOS chat strip. Evan chose this over a vertical chat/terminal split because a split shrinks the terminal and resizes tmux on every toggle.

## Behavior

- **Where:** pinned to the top of the chat (in `LeoChatLayoutHost`, `macos/Sources/Features/Leo/Chat/LeoChatPane.swift`), overlaying the chat only. It is never drawn over the terminal, the browser, or the bottom pane. The chat's content inset grows by the strip's height so no message hides under it.
- **Look:** follow iOS. The last 5 non-blank content rows in 11 pt monospaced text, plain (no colour), with rounded corners. Colours follow the window's light/dark appearance: dark uses the iOS terminal palette background and text; light is a subtle tint (primary label colour at 7%) over an opaque text-background card, so scrolled messages never show through, with primary-label text and a secondary-label title and chevron. iOS stays dark. Every row has a fixed height, so the strip never changes size as output arrives. A title row holds a state dot (green when live), "Live", and a hide chevron.
- **Content:** the same row filter as iOS (`TerminalStripLines.rows`). It drops tmux's status row, stops at Claude Code's input box, and keeps the last 5 non-blank rows.
- **Click:** clicking the strip switches the agent to its terminal: the view choice goes to `.terminal`, or, in the IDE layouts, the pane's Agent tab is selected and the pane expanded.
- **Hide chevron:** hides the strip for this agent's chat until it is reopened. A small "Live" button in the chat header brings it back. The choice is not persisted (same as iOS).
- **No terminal surface** (agent stopped or disconnected, attach exited, not yet attached): no strip.

## When it shows

A new setting, **Settings ▸ General ▸ Chat ▸ "Live terminal in chat"**:

| Option | Strip shows when |
|---|---|
| **When the terminal is hidden** (default) | chat is on screen and the agent's terminal is not |
| Always | chat is on screen (including side by side) |
| Off | never |

"The terminal is hidden" means either:
1. `LeoChatLayout == .chatReplacingTerminal` (chat chosen and the content is under 801 pt wide), or
2. (Amended during planning.) In the IDE layouts (`.dock` / `.split`), the whole terminal-and-chat column moves into the pane's Agent tab, so rule 1 applies inside that tab. When the pane is collapsed or showing another tab, the chat is off screen as well: no strip, and no polling.

Both cases go into one pure function, `stripVisible(mode:, chatOnScreen:, terminalOnScreen:, hasSurface:, userHidden:) -> Bool`, which gets unit tests.

## Data source

- Read the agent's existing Ghostty `SurfaceView` text (`cachedVisibleContents`). Under the chat, the surface stays mounted and attached to tmux. There is no second tmux client and no resize. Local and remote agents share the same attach path.
- Poll every 500 ms (the cache's time-to-live) only while the strip is shown and the window is visible (`LeoWindowSession.isWindowVisible`). Re-render only when the filtered rows change.
- Ghostty has no "content changed" callback, so polling is the v1 design.

## Settings storage

A `LeoLiveTerminalInChatSetting` `ObservableObject`, modelled on `LeoChatImageOpenSetting` and `LeoBuiltInPaneSettings`. It stores an enum raw value under `leo.chat.liveTerminalMode` and publishes on write. It does not observe UserDefaults: an observer on `queue: .main` caused the quit deadlock.

## Feature surfacing

A one-line entry in the next What's New sheet: "Live terminal in chat: see what an agent is doing while the chat covers its terminal. Settings ▸ General."

## Tests

- `TerminalStripLines` moves to LeoKit with its existing tests. iOS imports it from there, with no behaviour change.
- Unit tests: `stripVisible` for every mode × terminal-hidden case, IDE pane states, no surface, user-hidden.
- Setting model: round-trips the value, defaults to the hidden-terminal mode.
- Snapshot: the strip in live state, on its own and at the top of a narrow chat.
- Manual check: narrow window plus Chat shows the strip and it updates as Claude works; widen to side by side and it disappears (default mode); click switches to the terminal; IDE dock on a narrow Agent tab shows the strip.

## Out of scope

- Vertical chat/terminal split.
- Colours and the cursor in the strip.
- Changes to the iOS strip beyond moving the row filter to LeoKit.
- Any new daemon API.
