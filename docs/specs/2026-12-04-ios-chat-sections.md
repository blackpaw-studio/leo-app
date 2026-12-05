# iOS Chats tab grouped by sidebar sections

Date: 2026-12-04 · Status: approved by Evan (Leo Chat, 2026-12-04)
Platform call: **iOS only.** The Mac has no chat list; its agent sidebar is already grouped by sections.

## Problem

The iOS Agents tab groups agents by the daemon's sidebar sections (e.g. "Assistants"), the same sections as the Mac sidebar. The Chats tab is one flat list. With 180+ agents, the threads Evan cares about get lost.

## Behavior

1. **Where it applies.** The Chats tab's **All** and **Working** filters group their rows by section. **Needs you**, **Done**, and search results stay flat, as they are today.
2. **Grouping source.** It uses the same per-daemon layout the Agents tab uses (`Fleet.State.sections` / `session.layout`), grouped by `LeoSectionGrouping` on agent name. Grouping is per daemon:
   - Each daemon's sections appear in that daemon's layout order.
   - Each daemon has its own "Other" block for rows that are in no section.
   - Daemons appear in the order the Agents tab uses.
3. **Headings.**
   - Each non-empty section gets a heading with its name.
   - Ungrouped rows go under **"Other"**.
   - With more than one paired daemon, headings carry the daemon name ("Dionysus · Assistants", "Dionysus · Other"), matching the Agents tab's per-daemon headers.
4. **Empty sections are hidden.** If a daemon has no layout, or no section on it has a row, its rows show without any heading, exactly as today.
5. **Rows are unchanged.** Every section renders normal chat rows (last message, unread, running state). Section styles (Rows/Tiles/Compact/Chips/Focus) and per-section sort are Agents-tab only; Chats ignores them.
6. **Order inside a section** is today's chat order: Needs you, then Working, then the rest, then newest message, then name.
   - When headings are shown, the `assistant` agent is no longer forced to the top. It sorts like any other row, inside its own section.
   - When no headings are shown, today's order (including the assistant tie-break) is kept unchanged.
7. **Which rows count.** The set of rows is unchanged: thread rows, plus running agents with no thread yet. A stopped agent stays in its section, as on the Agents tab. A row whose agent is no longer in the daemon's fleet (deleted) goes under "Other". With several daemons where one has headed sections and another has none, the headingless daemon's rows form a block without a heading, in daemon order, and keep the assistant pin. If no daemon shows headings, the list is exactly today's merged flat list.
8. **Live updates.** Layout changes (`sidebar_layout_changed`, a section created or renamed, an agent moved through the long-press "Move to Section") regroup the list without a relaunch. They must not lose the selection on iPad.
9. **No new chrome.** There are no collapsible sections and no per-section unread counts. The global unread badge and the empty state behave as today.

## Constraints

- The filter bar is section 0's header today. The first heading must coexist with it, using the existing `title:` path on the filter bar, so the first section title still shows.
- Diffable IDs stay `Item.row(AgentRef)`. Section IDs must be stable per daemon and section, so a row moving between sections animates as a move rather than a reload.
- Put the grouping and ordering logic in a testable model in LeoFeatures (e.g. alongside `ChatList.rows`). Reuse `LeoSectionGrouping`; don't fork it. `AgentsLayoutPlan` and the Agents cell kinds are not used.

## Testing

Model-level unit tests in LeoFeatures, one per behavior:
- grouping by section with layout order kept
- the "Other" block
- empty sections dropped
- no layout means a flat list with no headings
- Working filter grouped; Needs you, Done and search flat
- chat order within a section
- assistant not pinned when grouped and pinned when flat
- a deleted agent goes to "Other" while a stopped one stays in its section
- daemon-prefixed headings only with more than one daemon
- a layout change regroups the list

Visual check: a simulator screenshot of the Chats tab against a stub daemon with an "Assistants" section.

## Out of scope

- Section editing on iOS (B-499).
- Collapsing sections and section unread counts.
- Mac changes.
