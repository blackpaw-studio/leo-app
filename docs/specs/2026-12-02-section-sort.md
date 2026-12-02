# Section Sort

**Status:** draft · **Platforms:** both. The sort logic lives in LeoKit and the field is stored by
the daemon. Only the Mac can change it in v1, matching section editing (iOS editing is in the
backlog). iOS shows sections in their sorted order.

## Problem

Sidebar sections (docs/specs/2026-12-01-sidebar-sections.md) only have a manual order. People want
a section ordered by name, by activity, and so on, without dragging agents around by hand.

## Decisions (settled with Evan)

1. **Modes:** Manual (default), Name, Recent Activity, Status, Created.
2. **Scope:** user sections only. The automatic Running and Stopped groups keep today's global
   sidebar sort (`LeoSidebarSortOrder`), which is unchanged.
3. **Reordering a sorted section by drag** switches that section to Manual. The new manual order is
   the order shown at the moment of the drop, with the drop applied (as in Finder).

## Data model (daemon, leo repo)

- Each section gains `sort: "manual" | "name" | "activity" | "status" | "created"`.
- Old layouts have no `sort` field and read as `manual`.
- The daemon rejects unknown values with 400.
- **Forward compatibility:**
  - A PUT that leaves out `sort` on a section with a known `id` keeps that section's stored sort.
  - A new section created without `sort` gets `manual`.
  - This stops an older app's edits from silently resetting sorts.
- `agents` keeps holding the manual order. Sorting never rewrites it, so switching back to Manual
  from the menu restores the last manual order.
- Created order needs a creation time: the daemon adds `spawned_at` (RFC 3339) to the agent list
  JSON (`/agents`, `/api/v1/agents`). The value is already stored as `agentstore.Record.SpawnedAt`.
- As usual, the daemon change goes up as a PR that the `leo` agent reviews and merges.

## Ordering rules (LeoKit, pure function, shared by Mac and iOS)

| Mode | Order | Tie-break |
|---|---|---|
| Manual | stored `agents` order | — |
| Name | display name, ascending, localized and case-insensitive | name |
| Recent Activity | last activity, newest first; agents with no activity time go last | display name |
| Status | needs you → working → running or idle → stopped | display name |
| Created | `spawned_at`, oldest first; agents with no value go last | display name |

- The last-activity time is the one the apps already use:
  - Mac: `metadata.lastActiveAt`, from the observe snapshot.
  - iOS: `lastActivityAt`.
- Recent Activity uses the same anti-churn rule as today's global activity sort (the active-streak
  tier in `LeoSidebarLayout.sorted`). That rule moves into LeoKit so both platforms share it. The
  Mac global sort then calls the shared rule, and its existing churn tests must still pass.
- Needs You still takes precedence over sections, as it does today.

## Client behavior

- **Mac section header context menu:** a new "Sort By ▸" submenu between Density and Delete. It
  lists Manual, Name, Recent Activity, Status and Created, with a checkmark on the current mode.
  Choosing a mode is one `setSort` operation, sent through the existing layout writer (409 retry).
- **Drag within a sorted section:**
  - One operation sets `sort = manual` and `agents =` the order shown, with the move applied.
  - Moving an agent into a sorted section from elsewhere adds it to `agents` and keeps the sort.
  - Agent drag returns with the AppKit drag-source work, which is being planned separately. Until
    then, these rules apply to its operation and are covered by LeoKit tests.
- **iOS:** sections show in their sorted order. "Move to Section" works as before. iOS has no sort
  control in v1; adding one joins the iOS section-editing backlog item.
- **Accessibility:**
  - The section header's accessibility value includes the sort when it isn't Manual, for example
    "sorted by name".
  - VoiceOver row order follows the order shown.

## Out of scope

Reversing the sort direction, sorting the automatic groups, rule-based or automatic sections,
a sort control on iOS.

## Testing

- **LeoKit:**
  - the ordering rules for each mode, including ties and missing times
  - the `setSort` operation
  - drop-in-sorted-section switches to Manual with the order shown
  - decoding a layout with no `sort`, and one with an unknown `sort`
  - the shared anti-churn rule
- **Daemon:**
  - validating `sort`
  - a PUT that omits `sort` keeps the stored value
  - a new section defaults to manual
  - `spawned_at` appears on the agent list
- **Mac:**
  - the Sort By menu state
  - the existing global-sort churn tests still pass
- **iOS:** a reducer or snapshot test showing a section in sorted order.
- **Done when:**
  - Against a scratch daemon, a Mac screenshot shows a section sorted by Name and another by
    Status.
  - The iOS Agents tab shows the same order.
  - Changing the sort on the Mac updates iOS without a restart.
