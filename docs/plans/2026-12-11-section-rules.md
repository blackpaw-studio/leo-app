# Plan: Section rules (spec: docs/specs/2026-12-11-section-rules.md)

The spec is the source of truth wherever this plan disagrees with it.
Parity: both platforms. The daemon places agents. LeoKit holds the model, resolver and client. The editor is Mac-only; the iOS editor is deferred to the backlog.
Order: Phase A merges and ships in a leo release before Phase B's integration gate. B1–B6 can be built against a local daemon build.

## Resolved open questions (orchestrator, 2026-12-11)
1. **Section-name limit:** 40 characters, matching `sidebarlayout.MaxNameLength`. The spec has been corrected to say so.
2. **Why text:** it names the section only when the emoji or color source rule sets one. iOS does not fetch the rules for this.
3. **What counts as creation:** Spawn, task ensure-exists (SpawnFromTemplate) and copy (spawnFromAgent) all count. Moves (Receive), boot restore, rename and Start do not.
4. **New-section defaults:** match what the apps send when they create a section. The implementer checks LeoKit's create-section operation and copies its density, style and sort. If that is unclear, use `rows` / `""` / `manual`.
5. **Ungrouped flash:** an agent may show as ungrouped for one event before it moves. Accepted.
6. **Vectors drift check:** a follow-up, not part of this work.

## Phase A — daemon (`~/.leo/agents/leo`, worktree `~/.leo/agents/.worktrees/leo/section-rules`, branch `feat/section-rules`; PR reviewed and merged by the `leo` agent)
Verify (targeted): `go test ./internal/config/ ./internal/agent/ ./internal/sidebarlayout/ ./internal/web/ ./internal/daemon/ ./internal/observe/... ./internal/service/ -run '<filter>'`

A1. **Config field** (`internal/config/appearance.go`)
- Add `Section string` (`yaml:"section,omitempty" json:"section,omitempty"`) to `AppearanceRule` and to `appearanceRuleFields`. Carry it through `UnmarshalYAML`, `MarshalYAML` and the malformed-rule message.
- `Problem()`:
  - The no-value message becomes "rule must set a color, an emoji, or a section".
  - The section, once trimmed, must be 1..`MaxAppearanceSectionLength` runes.
- `const MaxAppearanceSectionLength = 40`. Add a test, outside the config package to avoid an import cycle, that asserts it equals `sidebarlayout.MaxNameLength`.
- Failing tests first:
  - `appearance_test.go`: a section-only rule is valid; whitespace-only is invalid; 41 runes is invalid; YAML round-trips.
  - `follow_appearance_test.go`: a follower inherits the lead's `section`.
  - `cli/validate_appearance_test.go`: an over-long section is reported.

A2. **Resolver** (`internal/agent/appearance.go`)
- `ResolveSection(rules, facts) (name string, ruleIndex int, ok bool)` returns the first valid matching rule that sets a section, with the value trimmed. It runs independently of emoji and color, and there is no manual override.
- `AgentSection(cfg, name, template, override)` shares its facts-building helper with `AgentAppearance`.
- Vectors (`internal/agent/testdata/appearance-vectors.json`): add an optional `"expected_section": {"section","source":"rule:N"} | null`, where a missing value means null. New cases:
  - a section-only rule;
  - an earlier matching rule without a section is passed over for a later one with a section;
  - the emoji comes from rule 0 and the section from rule 1;
  - an `environments` condition does not match an agent with `[]` environments;
  - an invalid rule is skipped and later indices are kept;
  - the value is trimmed.
- Failing test: extend the vector test so it checks `ResolveSection` on every case.

A3. **Store placement** (`internal/sidebarlayout/store.go`; new `placement.go` if store.go passes ~300 lines)
- Types: `PlaceRequest{Agent, Section}` and `PlaceResult{Placed []{Agent,Section}; CreatedSections []string}`, with JSON tags `agent`, `section` and `created_sections`.
- `(*Store).PlaceAgents(reqs)` works on one clone under `mu` and does one `commitLocked`:
  - It skips an agent already in any section.
  - It matches the section name case-insensitively and keeps the stored name.
  - Otherwise it appends a new section with a UUID id and the defaults from resolved question 4.
  - It runs `Validate(next)` before committing. A `*ValidationError` means nothing is stored.
  - If nothing changed, nothing is committed and no event is published.
- Promote `github.com/google/uuid` to a direct dependency.
- Failing tests:
  - create-if-missing appends the section, bumps `rev` by 1 and publishes `sidebar_layout_changed`;
  - "incident" joins an existing "Incident" section and the stored name is kept;
  - an agent that is already grouped causes no write and no event;
  - a batch is one rev bump;
  - a write failure leaves the in-memory layout unchanged;
  - 20 sections returns a ValidationError.

A4. **Creation hook** (`internal/agent/manager.go`, new `internal/agent/section_placement.go`)
- `CreateObserver{AgentCreated(rec Record)}` plus a nil-safe `SetCreateObserver`, mirroring `SetNameObserver`.
- Call it once, after a successful spawn and `agentstore.Save`, in `spawnShared` (around :880) and `spawnWorktreeCore` (around :1209).
- Never call it from `Receive`, `service.RestoreAgents`, `RenameAgent` or `Start`.
- `SectionPlacer{Store, Config func() (*config.Config, error), Logf}`:
  - `AgentCreated` resolves the section. With no rule it makes no store call.
  - On a store error it logs `sidebar layout: placing %q by appearance_rules[%d] (section %q): %v` and returns. The spawn never fails.
  - `ApplyUngrouped(agents)` sends one batch.
  - If `agent` → `sidebarlayout` creates an import cycle, move the types into `observe`.
- Wire it in `internal/service/process.go` `wireManager` when `o.Sidebar != nil`.
- Failing tests, using a fake store plus the harness in `manager_observe_test.go`:
  - spawn places the agent;
  - no matching rule means no call;
  - an agent dragged in before the hook is skipped (real Store);
  - a store error still returns the Record with a nil error;
  - restore, rename and Receive never fire the hook;
  - with a real Store, the second spawn joins the section the first one created.

A5. **Route `POST /sidebar/layout/apply-rules`**
- Handler `SidebarLayoutApplyRulesHandler` in `internal/web/handlers_sidebar_layout.go`. Register it in `internal/daemon/server.go` (near :411) and in `internal/web/web.go:786` (`/api/v1/...`) with `requireOperatorToken`, like PUT.
- Response is `{placed:[{agent,section}], created_sections:[]}`; the arrays are never null. No store returns 503; a ValidationError returns 422.
- Failing tests:
  - only ungrouped agents that match are placed;
  - the arrays are empty, not null;
  - no store gives 503;
  - a full layout gives 422.

A6. **Feature flag**
- Add `FeatureSectionRules = "section_rules"` in `internal/observe/event.go` and append it to `Features()`.
- Update the expected lists in `observe/httpapi/httpapi_test.go:126` and `observe/clamp_test.go:69` first.
- `web/appearance_routes_test.go`: GET and PUT round-trip `section`; PUT with 41 runes returns the indexed error.

A7. **Docs and PR**
- `docs/configuration/appearance.md`: document the `section` field, the creation-only behavior and apply-rules.
- Push the branch and open a PR on blackpaw-studio/leo. The `leo` agent reviews and merges it.

## Phase B — apps (`leoterm`, branch `feat/section-rules`)
Verify:
- LeoKit: `cd Packages/LeoKit && swift test --filter '<Suite>' && swiftlint lint --strict`
- Mac: run in the background under `heavy`: `cd macos && DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer xcodebuild test -project Ghostty.xcodeproj -scheme Ghostty -destination 'platform=macOS,arch=arm64' -derivedDataPath /tmp/dd-sr -skipMacroValidation CODE_SIGNING_ALLOWED=NO -only-testing:GhosttyTests/<Suite>`. Delete `/tmp/dd-sr` afterwards.
- iOS: `cd ios/LeoFeatures && swift test --filter AgentAppearance`

B1. **Vectors and model**
- Copy leo's `internal/agent/testdata/appearance-vectors.json` byte for byte to `Packages/LeoKit/Tests/LeoKitTests/Fixtures/appearance-vectors.json`, then `cmp` it against the original.
- `LeoAppearanceRule`:
  - `section: String?`, trimmed on decode, with empty becoming nil and nil left out when encoding;
  - `problem` mirrors A1 word for word;
  - `MaxSectionLength = 40`.
- `LeoAppearanceResolver.resolveSection(rules:facts:)`.
- Failing tests: `LeoAppearanceResolverTests` over `expected_section`, and `LeoAppearanceWireTests`.

B2. **Capability and client**
- Add `LeoDaemonFeatures.Feature.sectionRules`.
- `LeoSectionLayoutClient.applySectionRules()` calls `POST /sidebar/layout/apply-rules` and returns `LeoSectionRulesResult`. Add it to the HTTP implementation and the fake.
- Failing test in `LeoSectionLayoutClientTests`.

B3. **Why text**
- `LeoAppearanceText.sourceText` names the section when the source rule sets one (resolved question 2).
- Failing test in `LeoAppearanceTextTests`.

B4. **Mac rename**
- `LeoSettingsSidebarItem.swift:44` changes "Appearance" to "Agent Rules".
- The agent-row item that opens the rules tab becomes "Edit Agent Rules…" (`LeoAgentRow.swift:279`, `LeoAgentTitleMenuItems.swift:65`). Confirm it opens the rules tab, not the per-agent sheet.
- Update the assertions in `LeoSectionMenuBuilderTests` and `LeoAgentRowAppearanceTests` first.

B5. **Mac editor**
- `LeoAppearanceSettingsModel` gains `supportsSectionRules`, rows with a `section`, `sectionNames` injected from the host layout, and `applySectionRules()` setting `applyResultText`.
- `applyResultText` reads like "Placed 3 agents · created Incident", with 0, singular and multiple-created variants.
- Failing tests in `LeoAppearanceSettingsModelTests`:
  - without the capability, the field and button are hidden and save sends no section;
  - section round-trip;
  - result-text variants;
  - preview shows the resolved section.
- Views (TDD exception for UI styling):
  - `LeoAppearanceEditor`: an optional Section NSComboBox that accepts free text, the spec caption under it, and the Apply button in `LeoListBottomBar`;
  - `LeoAppearanceRuleRow`: a section chip.
  - Take a Peekaboo screenshot and inspect it.

B6. **iOS**
- `AgentAppearance.swift` picks up the why text from B3.
- Failing test in `AgentAppearanceTests`.
- Add an "iOS Agent Rules editor" idea to the autopilot backlog (`/idea`).

B7. **Integration gate**
- After the leo release bump lands: full LeoKit, Mac (`heavy`) and LeoFeatures suites.
- Live end-to-end with the isolated daemon recipe for spec acceptance 1–5.
- Mac and iOS screenshots, then a fresh-context review.
