# Back / Forward in the Mac sidebar

**Goal:** step back and forward through the agents you had open, like a browser.
**Platform:** Mac only. iOS already has Back through its navigation stack, so the
history type stays in the Mac app, not LeoKit.

## What you see

- `‹` and `›` buttons in the sidebar header, right side, before `+`:
  `Agents ………… ‹ › +`. Same borderless style and size as `+`. The title
  truncates before the buttons shrink.
- A button is dimmed when there is nowhere to go. Its tooltip and VoiceOver
  label name the destination, e.g. "Back to olympus (⌃⌘[)".
- Menu items **Back** and **Forward** next to the existing agent navigation items,
  with the same enabled state. They work with the sidebar collapsed.
- Shortcuts: **⌃⌘[** back, **⌃⌘]** forward. They work with the terminal, chat,
  editor or browser pane focused. ⌘[ and ⌘] are taken: they move between
  splits, and go back and forward in the browser pane.

## What counts as a step

- An entry is anything the window's content area **shows**: an agent, a dispatch,
  a plain terminal, or the Inbox. Every deliberate route counts: click, Return,
  search, ⌘1–9, Jump to Next Needing Attention, notifications, chat, menu bar.
- Arrowing through the list only highlights rows, so it adds nothing.
- Automatic changes add nothing: launch, reconnect, an agent disappearing, a
  dispatch falling back to its parent, or focus reports.
- The row a window opens on is the starting point: it adds no step by itself, but
  after your first move Back returns to it.
- ⌃Tab / ⌃⇧Tab: rows left within 1 second are passed over; only the row you
  stop on is kept.
- Showing what is already shown adds nothing.
- Going somewhere new after Back drops the forward entries.

## Rules

- History is **per window**, keeps the latest 50 entries, and is not saved across
  launches. The buttons act on the window they are in; the menu and shortcuts
  act on the key window.
- Back and Forward show the target exactly as clicking its row would. If another
  window already shows the agent, that window comes forward, as it does on a
  click, and neither window's history changes.
- The target's row is revealed if its section is collapsed. A stopped agent opens
  its chat, as a click does.
- Entries for deleted agents and closed terminals are removed. Neighbouring
  duplicates left behind are merged.
- A finished dispatch is skipped rather than removed: after a daemon restart the
  list arrives before the dispatches it adopted, so a missing one proves nothing.
  The 50-entry cap bounds what is left.
- An agent on an offline machine stays in history but is skipped, so Back never
  does nothing. It is available again when the machine reconnects.
- Going back or forward never adds an entry or drops the forward ones, including
  through the attach and focus events it causes later.

## Design

- `LeoNavigationHistory`: an immutable value type (entries + position) with
  `visiting`, `goingBack`, `goingForward` and `pruned`. No AppKit.
- One recorder per window calls it from the "show" paths, not from
  `model.$selection`, which also changes on arrow keys and focus reports.
- The buttons, menu and shortcuts share one action. The shortcuts use
  `registerFixedShortcut` so they win over the terminal.

## Introducing it

A What's New card, with the shortcuts. There is nothing to configure, so no
Settings entry.

## Testing

- Unit tests for the history type: each rule above, one test per behaviour.
- Integration tests: arrowing adds nothing; Back does not record itself when its
  attach finishes late; two windows keep separate histories.
- Layout test: title and all three buttons fit without overlap at the minimum
  sidebar width.
- Live check: buttons and shortcuts in a scratch build with the terminal, chat
  and browser pane focused.

## Not included

A history list on long-press, mouse side buttons (terminal programs receive
them), trackpad swipes, customisable shortcuts.
