# Leo.app first-run onboarding — implementation plan

Spec: `docs/specs/2026-11-30-first-run-onboarding.md` (source of truth) · Date: 2026-11-30 · Platform: **Mac only**. Preset/merge/trigger logic goes in LeoKit (plain Swift, no SwiftUI) so iOS can reuse it later. No daemon changes.

## Verified facts

| # | Fact | Source |
|---|---|---|
| F1 | `/config/*` is served on the **unix socket** (prefix `""`, mode 0600, no token). The same routes are mirrored at `/api/v1/config/*` on the web listener behind the operator token. The app's local client uses the socket. | leo `internal/web/config_api.go:15-28`; app `Daemon/LeoDaemonClient.swift:213` |
| F2 | Template create is `POST /config/templates {name}` (201; 422 if the name is taken). Edit is `PUT /config/templates/{name} {values}`; it returns 404 if the template is missing, so PUT can't create. Both require `If-Match` (428 without it, 409 if stale). `values` accepts `workspace, harness, model, harness_options, permissions, idle_suspend_after, isolation, env, …` and rejects unknown keys. **Templates have no `effort` field.** Effort exists only on role targets. | leo `web/schema/registry.go:~158`, `config_resources.go:118` |
| F3 | Permission mode is `harness_options.permission_mode` and differs by harness. claude: `acceptEdits\|auto\|bypassPermissions\|default\|dontAsk\|plan`. codex: `read-only\|workspace-write\|danger-full-access\|approve-for-me` (default read-only). opencode uses a `permission` map. agy uses `mode`/`skip_permissions`. | leo `internal/harness/*/options.go` |
| F4 | Delegation routes: `POST /config/delegation/profiles {name}`, `PUT …/active {profile}`, `POST …/roles {name, template}` (the template must exist; the role is added to the **active** profile), `PUT …/profiles/{p}/roles/{r} {template, model, effort}`, `PUT …/roles/{r} {use_for}`. Every declared role must be mapped in the active profile. Model and effort are validated against the template's harness. | leo `web/config_api_delegation.go:156-169`, `config_delegation.go:134` |
| F5 | Effort allowlists: claude `low…max`; codex `minimal…xhigh` (no `max`); pi `off…max`; agy `low…max`; opencode `[A-Za-z0-9._-]+`. **Presets use only `low/medium/high/xhigh`, which every harness accepts.** Models: claude accepts any non-whitespace string (aliases `haiku/sonnet/opus` pass through); opencode needs `provider/model`. Harness name `antigravity` maps to binary `agy`. | leo `internal/harness/*` |
| F6 | `ValidName` is `^[A-Za-z0-9._-]+$`, excluding `.` and `..`. Chat names are stricter: `^[a-z0-9][a-z0-9-]{0,63}$`. | leo `config/delegation.go:26`, `chat/chat.go:89` |
| F7 | A fresh install seeds only `assistant` (`workspace: <leoHome>/workspace`, `remote_control: true`, no harness, so it uses the default claude/`sonnet`). There is no delegation block. | leo `setup/setup.go:~225` |
| F8 | The daemon's `doctor` checks only that binaries exist (`LookPath`), not auth, and it isn't exposed over the API. **The app must probe auth itself.** | leo `cli/doctor_*.go` |
| F9 | App client: `LeoConfigClient.add(_:name:values:ifMatch:)`, `update(…)`, `collection(_:)`, `delegation()`, `addDelegationProfile`, `setActiveProfile`, `addDelegationRole`, `setDelegationCell`, `setRoleUseFor`. Errors are `LeoConfigError` (`.conflict`, `.invalid`, `.revisionRequired`). Spawn goes through `LeoAgentActions.spawn(_:on:attach:dismiss:failure:)` (`LeoAgentActions.swift:382`) with `LeoSpawnRequest`. | LeoKit `Config/LeoConfigClient.swift:44`, `LeoDelegationAPI.swift:8` |
| F10 | `LeoProcessRunning.run(executable:arguments:timeout:)` already exists and can be injected. `macos/` uses synchronized folder groups, so new files need no pbxproj edit. Tests use Swift Testing. | `Features/Leo/CLI/LeoProcessRunner.swift:11`, `project.pbxproj:152` |

**Harness probes.** Checked on this machine 2026-11-30. Signed-out results were reproduced with a scratch `HOME`/`CODEX_HOME`. Nothing was ever logged in or out.

| Harness | Login cmd (Sign in sheet) | Auth probe → status | Install | Docs |
|---|---|---|---|---|
| claude | `claude auth login` | `claude auth status`: exit 0 with JSON `loggedIn:true` → Ready; exit 1 with `loggedIn:false` → Not signed in (verified) | `curl -fsSL https://claude.ai/install.sh \| bash` | code.claude.com/docs |
| codex | `codex login` | `codex login status`: exit 0 with "Logged in…" → Ready; exit 1 with "Not logged in" → Not signed in (verified) | `brew install --cask codex` | github.com/openai/codex |
| opencode | `opencode auth login` | `NO_COLOR=1 opencode auth list` (always exits 0): "0 credentials" → Not signed in; N≥1 → Ready. Only checks that credentials exist. | `brew install anomalyco/tap/opencode` | opencode.ai/docs |
| pi | `pi auth login` (see Q3) | `pi auth check --provider P --no-refresh --json` for P ∈ {anthropic, openai, google, openai-codex}: any `ready` → Ready; all `not_ready/credentials_not_configured` → Not signed in. The signed-in output hasn't been seen, so anything else → Unknown. | `npm i -g @earendil-works/pi-coding-agent` | pi.dev/docs/latest/quickstart |
| agy | — | **No reliable probe**: auth is in the keychain and `agy conversations list` exits 0 when signed out. Installed → **Unknown**. | official installer | antigravity.google/docs/getting-started |

Version comes from `<bin> --version`. Every probe gets a 5 s timeout, and a timeout or unparseable output → Unknown. A GUI app doesn't inherit the shell `PATH`, so binaries are resolved the same way `LeoClaudeOnboardingModel.locate()` does it, plus `~/.local/bin`, `/opt/homebrew/bin` and `/usr/local/bin`.

## Preset tables (LeoKit data)

**Harness rank** (choosing the *best usable* harness): claude > codex > opencode > pi > agy. Ready always outranks Unknown. Call the best one P and the second-best usable one S.

**Templates for use cases** (step 3). Names are fixed; on a clash, F-merge applies.

| Use case | Name | harness | model | harness_options | other |
|---|---|---|---|---|---|
| Coding in my repos (preselected) | `coding` | P | claude `sonnet`, otherwise unset | claude `permission_mode: acceptEdits`; codex `approve-for-me` | no workspace (spawn passes `repo`) |
| Personal assistant | `assistant` (normally already exists → kept) | P | as above | `remote_control: true` (claude) | `workspace: ~/.leo/workspace` |
| Scheduled / background jobs | `background` | P | as above | claude `acceptEdits`; codex unset (unattended `never`) | `idle_suspend_after: 1h` |

**Delegation templates.** Each harness used by a role gets `leo-<h>-reader`, which serves explore, plan and review. Its harness_options are claude `permission_mode: dontAsk` with `disallowed_tools: [Edit, Write, NotebookEdit]`, codex `read-only`, and nothing for the others. Each harness also gets `leo-<h>-worker`, which serves implement and uses the same options as `coding`. Models aren't set on the template; they come from role cells. Role `use_for` text is a constant in the preset file.

**Role cells** (model/effort). Non-claude harnesses always use an unset model, which means the CLI's own default; only effort varies. This avoids hard-coding model names that change quickly (codex is on gpt-6.2-sol locally today).

| Tier | explore | plan | implement | review |
|---|---|---|---|---|
| Economy | P reader · claude `haiku`/low · else low | P reader · `sonnet`/medium · else medium | P worker · `sonnet`/medium · else medium | S reader (P if no S) · `sonnet`/low · else low |
| **Balanced** (default) | P reader · `haiku`/medium · else low | P reader · `opus`/high · else high | P worker · `sonnet`/high · else medium | S reader (P if none) · `sonnet`/high · else high |
| Max quality | P reader · `sonnet`/medium · else medium | P reader · `opus`/xhigh · else xhigh | P worker · `opus`/high · else high | S reader (P if none) · `opus`/xhigh · else xhigh |

With one usable harness, every role uses it. That matches the spec. Profile names are `balanced`, `economy` and `max`.

## Units

Test command shorthands: **LK** = `swift test --package-path Packages/LeoKit --filter <Suite>` (check it on the first unit; fallback is the xcodebuild LeoKit scheme). **APP** = LEO.md build, then `xcodebuild test-without-building … -only-testing:GhosttyTests/<Suite>` (use the locked-Mac runner if needed). Run Xcode builds under `heavy`, in the background.

**Waves:** W1 = U1, U6, U8a in parallel · W2 = U2 and U3 in parallel · W3 = U4 · W4 = U5 · W5 = U7 · W6 = U8 (orchestrator).

- **U1 — Preset model (LeoKit, effort medium).** New `Packages/LeoKit/Sources/LeoKit/Onboarding/LeoSetupPresets.swift`: `enum LeoHarness`, `enum LeoHarnessStatus {ready(version), notSignedIn(version), notInstalled, unknown(version?)}`, `enum LeoSetupTier`, `enum LeoUseCase`, `struct LeoTemplateSpec {name, values: [String: LeoConfigValue]}`, `struct LeoRoleCellSpec`, `func leoSetupPlan(statuses:tier:useCases:) -> LeoSetupPlan`. First failing test: `LeoSetupPresetsTests` "claude+codex Balanced routes review to codex reader at high". Also cover every harness set × tier, single-harness collapse, and that efforts stay inside the common allowlist. Verify with LK `LeoSetupPresets`.
- **U2 — Merge, names, trigger (LeoKit, medium).** New `Onboarding/LeoSetupMerge.swift`:
  - `func leoSetupWrites(plan:existing: LeoSetupExisting) -> [LeoSetupWrite]` with `.kept(reason)` entries. Existing templates, roles, profiles and agents are never written. With no delegation block it adds a profile, activates it, then adds roles and cells. With an existing block it adds only the profile and its cells (see Q2).
  - `LeoAgentName.sanitize(_:)` produces lowercase `[a-z0-9-]`, starting alphanumeric, at most 64 characters, so names pass both F6 regexes. On a clash it appends `-2`.
  - `LeoOnboardingTrigger.shouldShow(daemonLive:agentCount:templateNames:state:isDevLaunch:forced:)`.
  - First failing test: `LeoSetupMergeTests` "existing `coding` template is kept and summarised, not written". Verify with LK `LeoSetupMerge|LeoAgentName|LeoOnboardingTrigger`.
- **U3 — Harness detection (app, medium).** New `macos/Sources/Features/Leo/Onboarding/Setup/LeoHarnessDetector.swift`. It takes an injected `LeoProcessRunning` and a binary resolver, runs probes concurrently off the main thread with the per-probe timeouts in the table, and parses the table's outputs. First failing test: `LeoHarnessDetectorTests` "claude exit 1 loggedIn:false → notSignedIn". Also cover all four statuses for each harness, a timeout giving Unknown, agy always Unknown, and opencode with ANSI output. Verify with APP `LeoHarnessDetectorTests`.
- **U4 — Setup executor (LeoKit, high: config integrity).** New `Onboarding/LeoSetupExecutor.swift`: `func run(_ writes: [LeoSetupWrite], client: LeoConfigClient, spawn: (LeoSpawnRequest) async throws -> LeoAgentRow, progress: (Int, LeoSetupItemState) -> Void) async -> LeoSetupOutcome`.
  - Order is fixed: templates, delegation, spawn.
  - Revisions chain through `LeoConfigRevisionTracker`.
  - A template is `add`, then `update(values)` unless `add` already applied the values.
  - It stops at the first error, keeps the daemon's text, and `retry` resumes from the failed item.
  - A `.conflict` triggers one refetch and re-merge, then fails visibly.
  - First failing test: `LeoSetupExecutorTests` "role write failure stops before spawn and reports daemon text". Verify with LK `LeoSetupExecutor`.
- **U5 — Setup window (app, high).** New `Onboarding/Setup/LeoSetupWindowController.swift` (fixed 640×520 titled `NSWindow`) and `LeoSetupFlowModel.swift` (step enum, Back/Continue/Skip, Continue enablement, focus-regain recheck), plus one view per step (SwiftUI is fine on Mac). Esc and ⌘W confirm a skip. Every control gets an AX label. Folder picking uses an `NSOpenPanel` limited to directories. The Sign in sheet reuses the terminal surface from `LeoClaudeOnboardingController.setUp()` (`:46`), parameterised by login argv, and re-detects when it closes. Review step shows kept versus new items and per-item progress, then selects the agent via `attach(row, .content)`. First failing test: `LeoSetupFlowModelTests` "Continue disabled on step 2 when all harnesses notInstalled/notSignedIn; enabled with one Unknown". Verify with APP `LeoSetupFlowModelTests`, plus a launch smoke run (`exit 124` = alive).
- **U6 — Tips (app, medium; independent).** New `Features/Leo/Tips/LeoTips.swift`: a `LeoTipPresenter` protocol with a TipKit implementation (`if #available(macOS 14, *)`) and an `NSPopover` implementation that stores state in defaults. Tip ids: newAgent, inbox (first ask), brief, drawer, delegation (first dispatch). One tip at a time. It's suppressed while the setup window is open, which is injected as a `isSetupOpen` closure. `resetAll()` brings tips back. Anchors: `LeoSidebarView.swift:153` for New Agent, `Settings/Delegation/LeoDelegationView.swift` for delegation. The implementer locates the inbox, brief and drawer-toggle controls (not pinned down yet). First failing test: `LeoTipSchedulerTests` "inbox tip waits for first ask; never two tips at once; suppressed while setup open". Verify with APP `LeoTipSchedulerTests`.
- **U7 — Wiring (app, medium).** Changes:
  - `App/AppDelegate.swift:586-618`: after the local snapshot lands live and the config is fetched, evaluate `LeoOnboardingTrigger`. Stay quiet while the managed status is `.awaitingApproval`/`.failed`, and show the existing status messaging instead.
  - `LeoClaudeOnboardingModel.snapshotLanded`: skip the offer when setup will show or has been completed or skipped. Keep the `claudeNotFound()` spawn-failure path.
  - Add Help › Set Up Leo… and Help › Reset Tips in code via `NSApp.helpMenu`, without editing the xib.
  - Defaults key `LeoSetup.state` (`completed|skipped`).
  - `LEO_FORCE_ONBOARDING=1` override; DEBUG and `LEO_SOCKET_PATH` launches count as dev launches.
  - First failing test: extend `LeoOnboardingTrigger` with a dev-launch case. Then do an app smoke check that a dev launch without the env var shows no window.
- **U8a — Empty demo daemon (script, low).** Add `scripts/marketing/seed-demo-fleet.sh up-empty`, which starts only the `main` daemon with a fresh config and no agents. Verify: `up-empty` followed by `curl --unix-socket … /config/templates` lists only `assistant`.
- **U8 — Real-app verification (orchestrator, after W5).**
  1. `seed-demo-fleet.sh up-empty`, then `launch-demo-app.sh <Leo.app> light LEO_FORCE_ONBOARDING=1` on the 2× virtual display.
  2. Probes run against the scratch HOME, so screenshot step 2 showing Not signed in / Not installed / Unknown. Then put a stub `claude` first on the daemon's and app's PATH; it answers `auth status` as `loggedIn:true` and runs the stub agent. Re-check on focus.
  3. Walk all six steps and the Sign in sheet, capturing each with Peekaboo `--capture-engine cg`. Repeat in dark mode (`theme dark`).
  4. Confirm the spawned agent is running and selected. Also confirm `GET /config/delegation` and the templates match the Balanced table, and that the daemon accepted every value.
  5. Help › Set Up Leo… against the populated config: choose Max, then Create. Diff `leo.yaml` before and after: only `profiles.max` and agent additions may appear.
  6. Check the tips appear one at a time.

  Copy the screenshots out of the worktree before `leo_release`, inspect every image, then post them to Evan. Key-press safety: keys go only to the demo app's windows, which are identified by their window title.

**Review gate:** U4 → `review.concurrency` (config integrity). U1–U3 and U5–U7 → `review`. The bar is P0/P1 or anything a fresh-install user can hit.

## Risks

- **R1** Probes are heuristics. opencode only checks that credentials exist, and pi's signed-in output hasn't been seen. Mitigation: Unknown still counts as usable, and spawn errors appear in step 6 with Retry.
- **R2** `add(…values:)` may ignore `values` on POST (the daemon body is `{name}`). U4 must check this against the real daemon and fall back to `update`.
- **R3** The claude reader preset (`dontAsk` plus disallowed write tools) hasn't been tested in a dispatch. U8 dispatches an explore through the new profile; if that fails, fall back to `plan` mode.
- **R4** Step 5 lets the user pick a folder that may not be a git repo, and how spawn handles a non-git `repo` hasn't been checked. U4 tests this against the isolated daemon. If spawn rejects it, step 5 shows an inline "not a git repository" notice.
- **R5** On a manual re-run, a kept template with a different harness makes our role cell's model override invalid. Merge then drops model/effort for that cell and says so in the summary.
- **R6** Probing from a GUI depends on resolving `PATH`. Binaries installed with nvm or bun may resolve to Not installed. Mitigation: login-shell lookup, as `locate()` already does.

## Open questions (defaults chosen; veto if wrong)

- **Q1** Non-claude harnesses get no model set, so tiers vary only effort for them. The alternative is pinning codex `gpt-6-luna` for Economy explore. Default: unset.
- **Q2** When a delegation block exists, `POST roles` also adds the role to the *active* profile. Default: add only the four roles that are missing (an addition, not an overwrite) and leave active-profile cells for existing roles untouched. The alternative is skipping new roles entirely.
- **Q3** Running `pi auth login` with no provider may not prompt for one. Default: if U8 shows it doesn't, add a provider menu (Anthropic/OpenAI/Google) to the Sign in button.
- **Q4** agy has no login command and is always Unknown, so it gets no Sign in button, only a docs link. Default: accept.
