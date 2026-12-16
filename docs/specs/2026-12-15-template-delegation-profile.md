# Template "Delegation profile" picker

**Status:** approved 2026-12-15. Revised the same day after the leo agent confirmed the schema.
**Platforms:** Mac and iOS. Both use the shared LeoKit config form engine.

## Goal

From leo v0.99.0, a template can have a `delegation_profile`. Agents and dispatches started from that template then resolve roles through that profile instead of the active one. This spec makes the field visible and editable in Settings ▸ Templates.

## What the daemon provides (leo v0.99.0, confirmed by the leo agent)

- `GET /config/schema` lists `templates.delegation_profile` with:
  - `type: enum`, group "Advanced", `advanced: true`, `restart: "agents"`
  - `options` generated live from the profiles: `{"value":"","label":"global default"}` first, then one option per profile
- An empty string clears the field. A PUT naming an unknown profile returns 422 with a field error.
- Renaming a profile rewrites the templates that reference it. Deleting a profile that a template references is refused with a 422. A template therefore can't point at a missing profile.

## App behavior

- No new UI code. The form engine already renders every `.enum` as a picker (`LeoConfigFormLayout.swift:178`). The field appears in the template editor's Advanced section on both platforms once the host runs leo v0.99.0 or later.
- If a template has no value, "global default" shows as selected. Choosing a profile sends that profile's name. Choosing "global default" over a set profile sends `""`.
- Changes that need an agent restart get the existing post-save "Restart Agents" banner.
- The option's label comes from the daemon. The leo agent has been asked to relabel it "None (use active profile)".

## Work

- Add a LeoKit test using an enum field whose options include an empty value:
  - starting from no value, nothing changes in the draft;
  - selecting a profile puts the profile name in the patch;
  - selecting `""` over a set profile puts `""` in the patch, not a dropped key and not null.
- If that last case fails, fix `LeoConfigDraft` so it sends `""`.
- Add `delegation_profile` to the Mac and iOS golden schema fixtures so both form layouts cover it.

## Out of scope

- A "used by" list in the Delegation pane (Evan's call, 2026-12-15).
- A picker built in the app from the delegation API. The daemon's enum makes it unnecessary.
