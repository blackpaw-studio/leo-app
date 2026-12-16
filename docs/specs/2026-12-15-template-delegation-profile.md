# Template "Delegation profile" picker

**Status:** draft, awaiting Evan's approval (2026-12-15)
**Platforms:** Mac and iOS. Both template editors use the shared LeoKit config form engine, so the logic goes in LeoKit. Each app only supplies its picker control, and both already render `.reference` fields.

## Goal

From leo v0.99.0, a template can have a `delegation_profile`. Agents and dispatches started from that template then resolve roles through that profile instead of the active one. This change makes the setting visible and editable in Settings ▸ Templates.

## Behavior

- The template editor gets a **Delegation profile** picker. Its options are every delegation profile by name, plus **None (use active profile)**, which leaves the field unset.
- It shows only when the daemon's `/config/schema` lists `delegation_profile` for templates. On older daemons the field is absent and nothing changes.
- A template that names a profile which no longer exists shows "<name> (missing)" as the selection, so the user can see the stale value and change it.
- Saving uses the existing per-key patch. Picking None clears the field, sending whatever the daemon defines as "clear" (confirmed with the leo agent before implementation).
- Daemon validation errors surface through the existing field-error path.

## Design

- Give `LeoConfigCollectionOps.load` an optional `transform`, mirroring `LeoConfigSingletonOps.load(transform:)`. For the templates resource, it calls `referencing("delegation_profile", to: <profiles>, emptyLabel: "None (use active profile)")`, the same precedent as the daemon pane's `default_host`.
- The reference options come from `client.delegation().profiles`, not from a config collection. If that fetch fails, fall back to a plain text field showing the current value, and never block the editor.
- If the schema types the field as an enum with options, use those options and skip the delegation fetch.

## Tests

LeoKit:
- With the schema field present, the templates form shows a reference picker whose options are the profiles plus None.
- With the field absent, nothing is shown.
- A missing profile is shown as "(missing)".
- Choosing None produces the clear patch, and choosing a profile produces a string patch.
- A failed profile fetch falls back to a text field.

App-level:
- Update the Mac and iOS config golden fixtures for the new schema.

Live check: use an isolated leo v0.99.0. Set the profile on the Mac, confirm `leo template show` (or the API) has it, and confirm iOS shows the same value.

## Out of scope

- Listing in the Delegation pane which templates use each profile (Evan, 2026-12-15).
- Showing the effective profile on agents or dispatches.
