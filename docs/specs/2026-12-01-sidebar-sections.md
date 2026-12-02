# Sidebar Sections

**Status:** draft · **Platforms:** Mac + iOS (shared logic in LeoKit; layout stored by the daemon)

## Problem

"Pinned" is a single flat list of full two-line rows. People who run many long-lived, repo-less
assistants (home, health, trader…) next to repo-bound coding agents end up with a long Pinned
block where the subtitle lines add little and the work in progress gets pushed down.

## Goal

Replace Pinned with user-defined, named **sections** per machine. Each section has a **density**:
`rows` (today's row) or `tiles` (compact emoji tiles). The layout is stored by the daemon, so Mac
and iOS show the same thing.

## Decisions (settled with Evan)

1. **Storage:** each daemon stores the layout for its own agents. Sections live under that
   machine's header and never span machines.
2. **Defaults:** existing Mac pins migrate into a "Pinned" section. A one-time suggestion offers to
   group repo-less agents into an "Assistants" tile section. Membership is always manual.
3. **iOS v1:** shows sections and their density, and can move an agent between sections from a
   long-press menu. Creating, renaming, reordering and deleting sections and changing density are
   Mac-only in v1. iOS editing goes to the autopilot backlog.

## Data model (per daemon)

```
SidebarLayout { rev: Int, sections: [Section] }
Section       { id: String (UUID), name: String, density: "rows" | "tiles", agents: [String] }
```
- `agents` holds agent names in display order. An agent is in at most one section.
- Validation (daemon rejects with 400): ids unique; name trimmed, 1–40 chars; no agent name in
  two sections; at most 20 sections; at most 200 agents in total.
- Names of agents that no longer exist are ignored at render time. The daemon prunes them when an
  agent is removed.
- Per-device UI state (section collapsed, suggestion dismissed) stays in the client's
  UserDefaults, not on the daemon.

## Daemon API (leo repo)

- `GET /sidebar/layout` returns `{rev, sections}`. A daemon that has never stored a layout returns
  `rev: 0, sections: []`.
- `PUT /sidebar/layout` takes `{base_rev, sections}`. It returns the new `{rev, sections}`, or
  `409` with the current layout when `base_rev` is stale.
- A layout change is published on the existing change stream clients already observe, so other
  open clients refresh without polling. The planner picks the exact mechanism.
- Older daemons answer 404. The Mac keeps today's local Pinned behavior for them, and iOS shows no
  sections.
- Per the leo repo process, the daemon change goes up as a PR that the `leo` agent reviews and
  merges.

## Client behavior

**Grouping order within a machine:** Needs You (unchanged: it still takes precedence), then the
user's sections in stored order, then the automatic Running / Stopped groups for agents in no
section.

**Writes:** every edit is one operation (move agent, rename, set density, reorder, create,
delete). The operation is applied as a pure function on the current layout and sent with PUT. On
409 the client takes the returned layout, applies the same operation again, and retries once. If
that also fails, it shows an error and keeps the server's version.

**Tiles density:**
- Each tile shows the agent's emoji (initials if there is none) on a rounded square, with the
  agent color as an accent, a status dot (running / working / stopped), and an attention badge.
- Stopped agents are dimmed.
- Tiles wrap to the sidebar width.
- Mac tooltip: name and detail line. Click, selection and the context menu work the same as on a
  row.

**Mac editing:**
- Agent context menu and menu bar: "Move to Section ▸" lists each section, then "New Section…",
  then "Remove from Section". This replaces Pin/Unpin.
- Drag agents to reorder them within a section or move them between sections.
- Drag section headers to reorder sections.
- Section header context menu: Rename, Density ▸ (Rows / Tiles), Delete. Delete confirms when the
  section is not empty, and its agents return to the automatic groups.

**iOS:**
- The Agents tab shows each daemon's sections under its daemon header.
- `tiles` sections use a grid of the existing `AgentRowTile`. `rows` sections use the existing
  rows.
- Long-press menu: "Move to Section ▸" and "Remove from Section".

**Migration (Mac):** on the first successful GET from a daemon that returns `rev: 0`, if this Mac
has local pins for that host, PUT a "Pinned" section (`rows`) with those agents, then clear the
local pins for that host. A per-host flag makes this run once. If the daemon already has a layout
(`rev > 0`), the local pins are cleared and not merged.

**Assistants suggestion (Mac):** shown in a machine's group when that daemon has 3 or more agents
with `repo == nil` that are in no section. It is a dismissible inline prompt: "Group N assistants
as tiles?" with [Create] and [Not now]. Create adds an "Assistants" section (`tiles`) with those
agents. The dismissal is remembered per host.

## Out of scope

Cross-machine sections, rule-based or automatic sections, section editing on iOS (backlog), sort
modes within a section, and changes to how Needs You works.

## Testing

- **LeoKit:** layout operations (move, reorder, create, delete, validation), grouping order,
  migration, and the 409 retry. All pure-function or client tests against a stubbed transport.
- **Daemon:** route tests for GET, PUT, 409, validation and pruning on agent removal.
- **Mac:** sidebar layout tests for section grouping and the old-daemon fallback.
- **iOS:** reducer tests for moving agents.
- **Done when:** a real-app screenshot of a Mac tiles section and of the iOS Agents tab, using a
  scratch daemon, shows the same layout on both, and a move made on iOS shows up on the Mac.
