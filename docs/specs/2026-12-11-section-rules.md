# Section rules: rules place new agents into sidebar sections

Date: 2026-12-11 · Status: draft, awaiting Evan's approval

## Goal

Evan already has an appearance rule that gives incident agents an emoji. He wants the same rule to also drop a new incident agent into an "Incident" sidebar section automatically when the agent is created.

## Decisions (Evan, 2026-12-11)

1. **Fires on creation only.** A rule places an agent once, when the agent is spawned. If Evan drags it out later, it stays out. Daemon restarts, renames and moves never re-place an agent.
2. **One rule list.** The section is a third setting on an appearance rule, next to `color` and `emoji`. The Mac Settings tab "Appearance" is renamed "Agent Rules".
3. **Missing section → create it.** The rule names a section. If the agent's machine has no section with that name (case-insensitive), the daemon creates it at the bottom of that machine's layout.

## Scope

### Daemon (leo repo, `~/.leo/agents/leo`)

- **Config:** `appearance_rules[]` gains an optional `section: <string>` field.
  - The value is trimmed and must be non-empty, at most 40 characters (the existing section-name limit, `sidebarlayout.MaxNameLength`).
  - Validation and follower-inherits-lead behavior follow the existing `color`/`emoji` fields.
- **Matching:** the existing conditions, ops and first-match-wins rule apply to each field independently. The section comes from the first matching rule that sets one.
  - For an agent with no environments, an `environments` condition doesn't match.
  - A rule with only `section` set is valid.
- **Placement:** placement runs in a hook fired from `agent.Manager` on agent creation (spawn), never on daemon boot, rename or move. When the hook fires:
  - **No matching section rule:** nothing happens.
  - **Agent already in a section:** the daemon leaves it alone, in case it was dragged there before the hook ran.
  - **Otherwise:** the daemon finds the section on that host's layout by case-insensitive name, creating `{name, default density/style/sort}` at the end if there isn't one. It appends the agent and writes through the `sidebarlayout` store, so `rev` bumps and `sidebar_layout_changed` is published.
  - **Errors:** a store error is logged with the agent name and the rule. It never fails the spawn.
- **Apply to existing:** a new route, `POST /sidebar/layout/apply-rules`.
  - It runs the same placement for every agent that is currently ungrouped on that host. Agents already in a section are never moved.
  - It returns `{placed: [{agent, section}], created_sections: [name]}`.
  - It is gated by a new feature flag, `section_rules`. The same flag gates the `section` field in `GET`/`PUT /appearance/rules`.
- **Tests:**
  - `testdata/appearance-vectors.json` gains section cases, which the LeoKit resolver must also pass.
  - New Go tests cover: placement on spawn; skip if already grouped; create-if-missing; case-insensitive name match; no re-placement on restart; apply-to-existing leaving grouped agents alone; a store conflict not failing the spawn.
- **Delivery:** shipped as a PR on the leo repo, reviewed and merged by the `leo` agent (per standing rule).

### LeoKit (shared)

- `LeoAppearanceRule` gains `section: String?`. `LeoAppearanceResolver` resolves it so the editor can preview which section a rule would choose.
- The client gets `applySectionRules()` for the new route, behind the `section_rules` capability.

### Mac app

- **Rename:** Settings → Appearance becomes **Agent Rules**. The agent-row menu item becomes "Edit Agent Rules…".
- **Rule editor:**
  - It gains a **Section** field: a combo box listing the host's current section names, which also accepts free text for a new name. The field is optional.
  - The caption under it reads: "Applied when an agent is created. Moving the agent later is not undone."
- **Rule row:** a rule with a section shows it as a chip next to the emoji/color preview.
- **Apply button:** an "Apply Section Rules to Ungrouped Agents" button calls the route and shows the result inline, e.g. "Placed 3 agents · created Incident".
- **Older daemons:** without `section_rules`, the Section field and the button are hidden.

### iOS

- Placement shows up automatically, because the Chats and Agents grouping already reads the daemon layout.
- The per-agent appearance sheet's "why" text also names the rule's section when it sets one.
- No rule editor, matching appearance today. An iOS Agent Rules editor stays on the backlog (B-item).

**Parity call:** this is for both platforms. The daemon does the placement, and LeoKit holds the model and resolver. The editor is Mac-only, as appearance's is today, because iOS has no rules editor yet. The iOS editor is deferred to the backlog.

## Out of scope

- New match fields (repo, machine, tags).
- Continuous enforcement and per-agent overrides.
- Rules that remove agents from sections.

## Acceptance

1. With the rule `name contains "incident" → emoji 🚨, section "Incident"`, spawning `incident-db-latency` on a host with no Incident section creates the section and the agent appears in it on Mac and iOS without a refresh.
2. Dragging that agent to another section and restarting the daemon leaves it there.
3. Spawning a second matching agent puts it in the existing Incident section, even if Evan renamed the section to "incident".
4. "Apply to ungrouped" places only ungrouped matching agents and reports the result.
5. Against a daemon without `section_rules`, the Mac app hides the Section field and the button, and nothing else changes.
