# Section Styles: Compact, Focus, Chips

**Status:** draft · **Platforms:** both. Style logic in LeoKit, value stored by the daemon. Choosing
a style is Mac-only in v1, like every section edit; iOS renders all three.

## Problem

A section draws its agents as `rows` or `tiles` (docs/specs/2026-12-01-sidebar-sections.md). Rows
are tall; tiles drop names. Evan picked three more styles from
docs/mockups/2026-12-02-section-styles/index.html:

- **Compact:** one 24 pt line per agent: color bar, state symbol, name, trailing unread or time. The
  detail line moves to the tooltip. For sections where names matter and subtitles add little.
- **Chips:** pill with glyph (emoji or initials), name, status dot and unread badge, in a wrapping
  grid. Names stay visible at near-tile density; long names truncate (about 9 characters at 220 pt).
- **Focus:** the section's focus agent gets a card (glyph, name, 3-line detail). The rest are 32 pt
  tiles under it. For "one main assistant plus many small helpers."

Sort By (docs/specs/2026-12-02-section-sort.md) applies to every style unchanged.

## Compatibility findings

- **Daemon** (`leo` `internal/sidebarlayout/validate.go`) accepts only `density` `rows|tiles` and
  answers 400 otherwise. The PUT decoder uses `DisallowUnknownFields`, so an old daemon also
  rejects any new field.
- **Shipped apps** decode `LeoSectionDensity` strictly (`LeoSectionLayout.swift`). One unknown
  density fails the whole layout decode. `LeoActivityClient` drops the event (`try?`), and that
  machine's sections stop updating or vanish. Every Mac ≤ 0.40.9 and every current iOS build
  would break the moment one section used a new value.
- **Conclusion:** don't add values to `density`. Add a separate, opaque `style` field. Old clients
  ignore it and keep rendering `density`.

## Data model

- `Section` gains `style: String`. `""` means "use density". v1 values: `compact`, `chips`,
  `focus`. `density` stays `rows|tiles` and is now the fallback for clients that don't know the
  style.
- When the app sets a style, it also sets the nearest density: compact→rows, chips→tiles,
  focus→tiles. Picking Rows or Tiles sends `style: ""`.

**Daemon (leo repo, PR merged by the `leo` agent):**
- Validate `style` as `""` or `^[a-z][a-z0-9-]{0,23}$`. The daemon doesn't know the style names, so
  future styles (Cards, Lanes…) need no daemon change.
- A PUT that omits `style` for a known section id keeps the stored style, unless the same PUT
  changes that section's `density`. Then it clears `style`, because an old client changed the
  density on purpose. A new section without `style` gets `""`. Same pattern as `fillUnsetSorts`.
- Always emit `style` (no `omitempty`) on GET and on the `sidebar_layout_changed` event. Its
  presence is the app's capability signal.

**LeoKit:**
- Add `LeoSectionStyle` with cases `rows, compact, tiles, chips, focus, unknown(String)`, following
  the `LeoSectionSort` pattern: the raw value round-trips.
- `LeoAgentSection.style` is resolved from `style` plus `density`. Unknown or empty falls back to
  `density`. An unknown density (from a future daemon) decodes as `rows`, never a throw.
- Track whether the daemon sent `style`, so the app encodes it only when the daemon supports it.
  That keeps every PUT valid on old daemons.
- Replace `setDensity` with a `setStyle` operation that writes both fields.
- Add a layout-kind helper (`list` for rows and compact; `grid` for tiles, chips and focus). Mac
  code that branches on `density == .tiles` uses it instead: tile agent ids, scroll target,
  offscreen attention, selection list-write guard.

## Focus rule

- The focus agent is the **first member of the stored manual `agents` order** that is visible
  (exists, and isn't pulled into Needs You).
- The section's sort orders only the helpers.
- This sidesteps the surprise a displayed-order rule would cause: under Recent Activity or Status
  the card would hop between agents as they work (a teleport). See Open decision 1.
- "Make Focus Agent" (Mac context menu) moves the agent to `agents[0]` without changing the sort.
- On the Mac, dropping a tile onto the card does the same.
- When the focus agent needs you, the next member takes the card until it returns. Needs You
  already does this to any row, so it's acceptable.

## Per platform

| | Mac | iOS |
|---|---|---|
| Compact | `LeoAgentRowView` with detail line hidden (new presentation flag), 24 pt. Dispatch child rows stay. | List cell without subtitle, 44 pt, unread/time as trailing accessory. Gains less height; still worth it. |
| Chips | `LeoTileFlowLayout` grid of a new chip view built from `LeoAgentTileView`'s glyph, dot and badge parts. 84 pt minimum chip width so names stay readable: 1 column at 220 pt, 2 at 300 pt (Evan, 2026-12-03). | Compositional grid, 2 columns on iPhone, 44 pt chips. |
| Focus | Card plus `LeoAgentTileView` tiles in one list row, like tiles today. | Full-width hero cell, then helpers in a horizontally scrolling tile row (orthogonal section) to save height. |

- **iOS:** no hover, so the detail line and full name come from the existing long-press preview
  and menu. Minimum touch target is 44 pt everywhere. `AgentsViewController`'s switch on density
  becomes a switch on style.
- **Choosing a style on iOS:** joins the existing iOS section-editing backlog item. No new deferral.

## Interaction (all three styles)

- **Selection and click:** same as a row or tile today. Selected chip or card gets the accent fill.
- **Keyboard:**
  - Compact uses the list's tagged rows, unchanged.
  - Chips and Focus step with `LeoSidebarArrowKeys` like tiles: card first, then tiles in reading
    order.
- **Context menu:** the existing agent menu, plus "Make Focus Agent" in Focus sections on the Mac.
- **Drag and drop:**
  - Compact behaves like rows. Chips and Focus behave like tiles: drop index from grid position.
  - Sorted-section rules from the sort spec still apply. Exception: a drop onto the Focus card sets
    the focus agent and keeps the sort.
- **Indicators:** every style shows state (working, compacting, error, done, stopped dimmed) and
  unread. Progress:
  - Compact and Chips put the percent in the tooltip or VoiceOver value. No bar.
  - The Focus card shows the task bar, as Rows does.
  - Chips and Focus helpers carry the subagent badge the way tiles do. Compact keeps the dispatch
    child rows instead.
- **VoiceOver:**
  - Each chip, tile and card is one element: label = display name; value = state, unread count,
    progress and detail line.
  - The card adds "focus agent".
  - Order follows the order shown.
- **Menu:** the section header's "Density ▸" becomes "Style ▸": Rows, Compact, Tiles, Chips, Focus,
  with a checkmark on the current one. On a daemon without `style`, the three new items are
  disabled with the tooltip "Update leo on this machine".

## Out of scope

Cards, Lanes and Summary styles. Choosing a style on iOS (backlog). A rule-based focus agent (for
example "most recently active"). Per-style settings such as the column count.

## Acceptance criteria

- **LeoKit tests:**
  - decoding with no `style`, each known style, an unknown style (falls back to density), and an
    unknown density (rows)
  - `setStyle` writes both fields
  - encoding omits `style` when the daemon never sent it
  - the focus agent is the first visible manual member under every sort, and skips a Needs You
    member
  - the layout-kind helper
- **Daemon tests:**
  - accepts the opaque `style`; 400 on a bad token
  - an omitted `style` is kept, and cleared when `density` changes in the same PUT
  - `style` is always emitted
- **Compatibility:** a layout with `style: focus` decodes in today's LeoKit as `tiles`. This is a
  regression test with the current decoder's fixture.
- **Mac:**
  - Style menu state and the disabled items on an old daemon
  - arrow keys reach the card and every chip
  - real-app screenshots against a scratch daemon of one section in each new style, at 220 pt and
    300 pt, light and dark
- **iOS:** snapshot or reducer tests for each style's layout. The Agents tab shows the same style as
  the Mac, and a change made on the Mac shows up without a restart.
- **Motion:** a Focus section sorted by Recent Activity, with helpers changing state. A frame trace
  shows the card never changes agent.

## Open decisions

1. **Focus agent under a non-Manual sort.** Recommend: manual-first, sort orders only the helpers
   (above). The alternative, first in the order shown, matches the mockup caption but the card hops
   under Activity or Status sort.
2. **Separate `style` field vs. extending `density`.** Recommend `style`. Extending `density` is
   simpler but breaks every shipped Mac and iOS build's sections for that machine.
3. **Menu name.** Recommend renaming "Density ▸" to "Style ▸". Focus isn't a density, and five
   items read better under one word.
