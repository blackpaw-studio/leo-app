# Sections: "Hide Stopped"

**Status:** draft, awaiting Evan's approval (2026-12-15)
**Platforms:** both. The flag is stored in the daemon and its logic lives in LeoKit. The Mac gets the toggle. iOS follows the flag in its Agents tab, but has no toggle, because section settings are only edited on the Mac today.

## Goal

A per-section option that hides that section's stopped agents from the sidebar, so finished or parked agents don't crowd out live ones.

## Daemon (leo repo, separate PR, reviewed and merged by the `leo` agent)

- `sidebar_layout` sections gain an optional `hide_stopped: bool`. When it's absent, the value is false.
- `GET` returns the field and `PUT` accepts it. A daemon that predates the field rejects it with a 400, so the app follows the `style` pattern described under LeoKit below.
- The app side can't ship until a daemon with the field is released.

## LeoKit

- Add `LeoAgentSection.hideStopped: Bool?`. Decode it when present. Encode it only when the daemon sent it, or when the user has set it on a daemon that supports it. This is the same rule as `styleRaw`.
- Add a `LeoSectionOperation.setHideStopped(id:, Bool)`, and make every `with(...)` copy carry the field.
- Add one pure function shared by both apps:
  `LeoSectionStoppedFilter.split(members:, isStopped:, keep:) -> (shown:, hiddenCount:)`
  - `keep` is the set of agents that always stay shown: the selected agent, any agent with unread chat, plus any agent the user has revealed.
  - "Stopped" means the resolved stopped tier. On the Mac that includes moved agents.

## Mac

- The section header context menu gets a **Hide Stopped** checkmark item between Sort By and Delete.
- When it's on, `LeoSidebarLayout.sections` filters each section's members through `split` before sorting. Visible rows, keyboard navigation and Jump all follow, because they derive from `sections`.
- When `hiddenCount > 0`, the bottom of the section shows a dim "N stopped" row. Clicking it reveals that section's stopped agents until you select an agent outside the section or the app restarts. While they're revealed, the row reads "Hide N stopped".
- The selected agent always stays visible, even when it's stopped.
- A stopped agent with unread chat stays visible too, keeps its unread badge, and is not counted in "N stopped". Once its chat is read it hides again. Mac reads `LeoChatUnreadStore`; iOS reads `ChatList.State.unreadCounts`; both pass `LeoChatUnreadCounts.unreadAgents` into `keep`.
- An empty section keeps its header, so you can still drop agents into it.
- Search ignores the filter. A non-empty query already bypasses the section layout.
- Drag and drop in manual sort: reordering among the visible agents keeps the hidden ones in the stored order (`reorderSorted` appends unseen members). A test covers this.
- If the daemon doesn't support the field, the menu item is disabled with the tooltip "Requires a newer leo daemon".

## iOS

- The Agents tab (`AgentsSnapshotBuilder.block`) applies the same `split`.
- When `hiddenCount > 0`, a dim "N stopped" cell at the end of the section reveals the hidden agents for the session.
- In the Focus style, the focus card is picked from the agents that are shown.
- The Chats tab is unchanged, so a stopped agent's chat history stays reachable.

## Tests

- LeoKit:
  - decode and encode with the field present and absent; an old daemon never receives the field
  - `setHideStopped`, and that every other operation keeps the field
  - `split`: kept-selected, revealed, all stopped, none stopped, moved agents
- Mac:
  - the layout filters only the sections that have the flag set
  - search bypasses the filter
  - the selected stopped agent stays visible
  - an unread stopped agent stays visible and uncounted
  - the "N stopped" row's count and its reveal
  - a manual reorder keeps hidden members
- iOS: the snapshot builder hides stopped agents, shows the reveal cell, and picks the focus card from the shown agents.

## Out of scope

- A global hide-stopped filter.
- A section settings UI on iOS.
- Hiding stopped agents in the Chats tab or the Inbox (the Inbox already excludes them).
