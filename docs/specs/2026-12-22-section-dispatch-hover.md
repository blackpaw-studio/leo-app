# Dispatches on hover in Tiles, Chips and Focus

**Status:** draft, awaiting Evan's approval · **Platforms:** Mac now, iOS deferred (see iOS)

## Problem

Rows and Compact list an agent's dispatches under it. Tiles, Chips and Focus draw no dispatch rows
and give no sign that an agent has any, so there is no way to open one from those sections.

Evan picked option A (2026-12-22) from docs/mockups/2026-12-22-section-dispatch-access/index.html.

## What the user gets

- **Popover:** rest the pointer on a tile, chip or Focus card and a popover beside it lists that
  agent's dispatches. Click one to open it. Agents without dispatches behave as they do today.
- **Count:** each agent with dispatches shows a small count, placed as in the mockup. It is a label,
  not a button; clicking it acts like clicking the agent.
- **Keyboard:** with an agent selected in the sidebar, → opens the same list.

## Popover

**Opens** after the pointer rests on an agent for 450 ms. Moving more than 4 pt restarts the wait, so
sweeping across the grid opens nothing. A mouse press cancels the wait.

**Stays open** while the pointer is on the agent or the popover, and while it travels between them.

**Closes:**
- 300 ms after the pointer leaves both. Heading toward the popover restarts that time.
- At once on Esc, opening a dispatch, clicking elsewhere, right-click, drag, scroll, a sidebar
  filter, a sheet, or the window losing key.
- At once when its agent leaves the grid (removed, moved to Needs You, section collapsed or
  restyled) or its last dispatch ends.

**Contents:**
- Header: agent name and detail line, repeating the tooltip it replaces, plus "4 of 7 running". When
  none are running it reads "2 open".
- The same dispatch rows as the Rows style: icon, name, time, Stalled state, nesting and disclosure.
  Click, ⌘-click and rows that can't be opened behave as they do there.
- The open dispatch is highlighted. The list updates live and scrolls when it is taller than the
  window allows.

**Focus:** opening or clicking the popover by pointer never takes keyboard focus from the terminal.
Opening a dispatch moves focus as it does from Rows.

**Tooltip:** suppressed only on agents that have dispatches.

## Count

- Blue: the number running, by the same rule as the badge on a collapsed row (nested included,
  stalled excluded).
- Gray: when none are running, the number still listed (idle, settling or stalled).
- Hidden when the agent has no dispatches. Ended dispatches leave the list, as today.
- VoiceOver: the agent's value gains "4 dispatches running" or "2 dispatches open", and the agent
  gains a "Show Dispatches" action.

The count and popover ignore collapsed subagents, both per agent and through Hide Subagents. A grid
has no disclosure control to undo a collapse, and collapsed rows already keep their count.
Disclosure of nested dispatches is still respected.

## Keyboard and selection

- → on a selected grid agent opens the popover with the first dispatch highlighted. ↑ and ↓ move,
  Return opens, ← or Esc closes. These keys apply only while the sidebar has keyboard focus. A
  popover opened this way ignores the pointer-leave timer until the pointer enters it.
- **Selection ring:** opening a dispatch keeps the ring on its agent in grid sections. Today the ring
  disappears.
- **Existing bug, fixed here:** in grid sections ↓, ⌘1–9 and ⌃Tab include dispatches that aren't
  drawn. They will skip those. Stepping from an open grid dispatch starts from its agent.

## Design

- **Hover state machine:** pure, with an injected clock. States: idle, resting, open, closing.
  It holds every timing rule above and does no view work.
- **Popover controller:** one per window, injected, keyed by agent ID, because grid views are reused
  for other agents. It owns the anchors, tracking areas and the popover.
- **Close signals:** the drag and right-click monitors consume their events, so they tell the
  controller directly. A second event monitor would miss them.
- **Popover type:** `NSPopover` closed by the controller. If a click in it makes it key, use a
  non-activating `NSPanel` instead.
- **Dispatch rows:** move the click and "can't open" wiring out of `LeoSidebarView` so the list and
  popover share it.
- **LeoKit:** the count (running, listed, and which to show) goes there for iOS to reuse. The rest is
  Mac pointer and view code.

## iOS

Deferred to the autopilot backlog. iOS ignores dispatch events today, so it needs the data first. It
has no hover; the equivalent is a count on the agent and a Dispatches submenu in the long-press menu.

## Discoverability

A What's New entry with the release. No setting: the popover only appears on agents with dispatches.

## Out of scope

Rows and Compact, a clickable count, a Dispatches context submenu on the Mac, a history of ended
dispatches, and actions such as cancel or release.

## Acceptance criteria

1. In all three styles, resting on an agent with dispatches opens its list, and clicking an entry
   opens that dispatch.
2. Sweeping across the grid opens nothing. Moving from the agent into the popover never closes it.
3. Every close trigger above closes it, with no popover or pending timer left behind.
4. If the grid re-sorts or updates while the popover is open, it still shows the same agent's
   dispatches, or closes.
5. While a terminal has focus, opening the popover by hover doesn't interrupt typing.
6. Counts match the rules above, including when subagents are collapsed or hidden.
7. ↓, ⌘1–9 and ⌃Tab never select an undrawn dispatch, and the ring stays on the owning agent.
8. → ↑ ↓ Return ← Esc and the VoiceOver action work as described.
9. Drag, right-click, click and double-click on tiles, chips and cards work as before.

**Testing:** unit tests for the state machine (fake clock), count, navigation order and selection. A
live run in all three styles, light and dark, at 220 and 300 pt, covers hover, drag, right-click,
scroll and typing in a terminal while the popover opens.
