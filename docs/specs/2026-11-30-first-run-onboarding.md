# Leo.app first-run onboarding

Date: 2026-11-30 · Status: draft for approval
Platform call: **Mac only.** The setup writes the local managed daemon's config and spawns a local agent. iOS pairs to an already configured daemon. Preset logic is plain data and lives in LeoKit so iOS can reuse it later. iOS onboarding goes to the autopilot backlog as an idea.

## Goal

A person who installs only Leo.app finishes setup looking at a running agent in their own project. Their templates and delegation are already sensible, and they learn the main UI through non-blocking tips. Today they get a silent daemon, an empty "No agents" sidebar and a one-off Claude offer.

## Decisions (Evan, 2026-11-30)

- End state: a **running first agent** in a folder the user picks.
- Delegation: a **preset derived from detected harnesses**, plus one question (Balanced / Economy / Max quality).
- Templates: one multi-select **use-case question** creates matching templates.
- Missing or unauthenticated harness: **guide inline** with status, install command or link, and **Sign in** in a terminal sheet. Re-check live.
- Walkthrough: **contextual popover tips**, not a tour.
- Trigger: **fresh configs only**, plus **Help › Set Up Leo…** to re-run. A re-run only adds.

## Setup window

A standalone titled window (setup-assistant pattern, not a sheet). Fixed size, about 640×520 pt. The step title sits at the top. **Back** and **Continue** are bottom-right, with Continue as the default button. **Skip Setup** is bottom-left. Esc and ⌘W ask before they skip. The flow is fully keyboard-operable, and every control has a VoiceOver label.

1. **Welcome.** The app icon, one sentence on what Leo is, and Continue.
2. **Coding agents.** One row for each harness: claude, codex, opencode, pi and Antigravity (`agy`). Each row shows a status: *Ready*, *Not signed in*, *Not installed* or *Unknown*, with the version when it's installed.
   - *Not installed:* a copyable install command and a docs link.
   - *Not signed in:* **Sign in…** opens a sheet with a real Ghostty terminal surface running that CLI's own login command.
   - Status re-checks when the window regains focus and when the sheet closes.
   - Continue is disabled until at least one harness is *Ready* or *Unknown*. *Unknown* means installed but the auth state can't be probed; it counts as usable.
   - Detection probes run off the main thread with a timeout, through an injected command runner.
3. **What will you use agents for?** A multi-select: *Coding in my repos* (preselected), *Personal assistant* and *Scheduled / background jobs*. Each choice maps to one template, defined in a LeoKit preset table, using the best Ready harness.
4. **Delegation.** One line explains it: "Your agents can hand off searching, building and reviewing to other models." Then a choice of Balanced (default), Economy or Max quality.
   - The app builds the role set (explore, plan, implement, review) and one profile from the detected Ready harnesses and the chosen tier.
   - A disclosure shows the resulting role → harness/model table, read-only.
   - When only one harness is Ready, every role uses it, with models varied by tier.
5. **Your first agent.** **Choose Folder…** opens an `NSOpenPanel` limited to directories. The name defaults to the folder name, sanitised to the daemon's `ValidName`, and can be edited. The template picker is limited to the templates created in step 3.
6. **Review & create.** A summary of what will be written: the templates, the delegation profile and the agent. **Create** writes the config and spawns the agent with per-item progress, then closes the window and selects the new agent.

## Writes and safety

- All writes go through the existing daemon config HTTP client (`LeoConfigHTTPClient`, `If-Match`) and the existing spawn path. There are **no daemon changes**.
- **Add-only.** Writing never overwrites an existing template, role, profile or agent. If a name exists, the step keeps the existing one and the summary says so.
- If no delegation is configured, setup writes the roles and profile and makes the profile active. If a delegation block exists, it adds the profile but does not activate it.
- Writes run in a fixed order: templates, then delegation, then spawn. If a write fails, setup stops, shows the daemon's error text with **Retry**, and does not roll back items that were already written; they are valid config.
- The window waits for a live local daemon. If the managed daemon is `.awaitingApproval` or failing, setup shows the existing status messaging and does not proceed.

## Trigger

- **Automatic:** shown when the local managed daemon is live and its config has **no agents and no templates other than `assistant`**, and setup has not been completed or skipped. The completed/skipped flag is stored in app defaults.
- **Replaces** the existing one-off Claude offer (`LeoClaudeOnboarding*`) for those users. Step 2 covers it.
- **Manual:** Help › Set Up Leo… is always available and add-only.
- Debug builds and `LEO_SOCKET_PATH` demo runs show it only when forced with `LEO_FORCE_ONBOARDING=1`, so dev launches stay quiet.

## Tips

- Five tips, shown one at a time, each anchored to its real control when that control is first relevant:
  - New Agent
  - Needs-you inbox (on the first ask)
  - Agent brief
  - Drawer and panes
  - Settings › Delegation (after the first dispatch)
- macOS 14+ uses **TipKit**. macOS 13 uses an `NSPopover` with the same copy and with shown/dismissed state in defaults.
- Tips never block input, are dismissed by clicking outside or pressing Esc, and never show while setup is open.
- **Help › Reset Tips** brings them back.

## Testing

- **LeoKit unit tests:**
  - preset derivation: harness set × tier → roles/profile, and use cases → templates
  - name sanitisation
  - add-only merge against existing config
  - trigger decision
- **App unit tests:** harness detection with an injected runner covering the four statuses and timeouts, and step navigation and Continue enablement.
- **Real-app verification:** run a fresh isolated daemon with `scripts/marketing/seed-demo-fleet.sh` (empty variant) and `LEO_SOCKET_PATH`. Walk every step at 2× with screenshots in light and dark mode, then confirm the spawned agent runs. Run setup again from the Help menu against a populated config and confirm nothing is overwritten.

## Out of scope

iOS onboarding (backlog idea); installing CLIs from the app; channel setup (Telegram, etc.); the user-profile questions from `leo setup`; remote/client-mode setup; Machines; a sequential tour; daemon changes.

## Facts to verify in planning

- The sign-in command and the auth-status probe for each harness. Any harness without a reliable probe reports *Unknown*.
- Which daemon listener serves `/config/*` to the app.
- Whether template schema fields (harness, model, permissions) can be written via `PUT /config/templates/{name}`.

## Addendum (2026-11-30, build)

- Tips use a single `NSPopover` presenter on every macOS version, not TipKit on 14+. TipKit anchors poorly to AppKit views, and a second persistence store would fight our scheduler. The presenter protocol still allows adding a TipKit presenter later.
- **Daemon changes (Evan, 2026-11-30):** this replaces "no daemon changes" for two gaps, done as a leo PR by the `leo` agent.
  1. Creating a delegation profile also creates the `delegation:` block when it is absent. Today every delegation write returns 404 on a fresh install.
  2. Spawn accepts a local folder as the agent's workspace. Today `repo` only takes `owner/repo`.

  Onboarding ships after the bundled daemon includes both changes. Until then the executor skips delegation visibly and duplicates a template for each agent.
