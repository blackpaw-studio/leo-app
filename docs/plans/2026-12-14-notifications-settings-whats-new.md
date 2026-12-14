# Plan: Settings ▸ Notifications + What's New (Mac)

Spec (source of truth): docs/specs/2026-12-14-notifications-settings-whats-new.md
Mockups: docs/mockups/2026-12-14-notifications-whats-new/png/ (pane: settings-{off,denied,held}-{light,dark}; sheet: whatsnew-b-{light,dark})
Platform: Mac only, as the spec says. iOS already has a notifications screen. iOS What's New stays a backlog idea.

## Where the logic lives
Pure units go in **LeoKit**, even though the feature is Mac-only. There is precedent: `LeoOnboardingTrigger` (Onboarding/LeoSetupMerge.swift:230) and the presence policy and heartbeat are Mac-only pure logic that already live in LeoKit. `swift test` there is also much faster than the xcodebuild suite. The cost is `public` API and `swiftlint --strict`.
Anything touching AppKit, UserNotifications, closures or SF Symbols stays in the Mac target.

## Commands
- LeoKit: `cd Packages/LeoKit && swift test --filter <Suite> && swiftlint lint --strict`. CI lints LeoKit separately, and the root lint skips it.
- Mac, targeted, in the background under `heavy`: `cd macos && heavy env DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer xcodebuild test -project Ghostty.xcodeproj -scheme Ghostty -destination 'platform=macOS,arch=arm64' -derivedDataPath $SCRATCH/dd-nwn -skipMacroValidation CODE_SIGNING_ALLOWED=NO -parallel-testing-enabled NO -only-testing:GhosttyTests/<Suite>`. Delete `$SCRATCH/dd-nwn` at the end.
- Mac lint: `swiftlint lint --strict --fix` at the repo root.

## Steps

### 1. Version comparison (LeoKit)
- New: `Packages/LeoKit/Sources/LeoKit/WhatsNew/LeoAppVersion.swift`. `public struct LeoAppVersion: Comparable, Sendable`, with `init?(_ string: String)` that parses numeric components and treats missing components as 0.
- Failing test first: `Tests/LeoKitTests/LeoAppVersionTests.swift`.
  - 0.41.10 > 0.41.9; 0.42 == 0.42.0; 1.0.0 > 0.99.99.
  - A non-numeric string (a tip build's commit hash) gives nil.

### 2. Card selection and install kind (LeoKit)
- New: `WhatsNew/LeoWhatsNewSelection.swift`.
  - `LeoWhatsNewCandidate {id, introducedIn: LeoAppVersion, isSatisfied: Bool}`.
  - `enum LeoInstallKind { fresh, existing }`.
  - `static func launch(lastSeen:, install:, current:, cards:) -> (show: [String], record: LeoAppVersion)`.
  - `static func all(_:)`: every card, newest first, each marked done when satisfied (for Help ▸ What's New…).
  - `static let legacyBaseline = "0.41.3"`.
  - `LeoInstallKind.derive(stateAtLaunch: LeoOnboardingState, setupWillShow: Bool, agentCount:, templateCount:)`.
- Failing tests, `LeoWhatsNewSelectionTests`:
  - Fresh install with no stored version: shows nothing, records the current version.
  - Existing install with no stored version: uses the 0.41.3 baseline, shows a 0.41.4 card.
  - Upgrade: shows only cards newer than the last-seen version.
  - A satisfied card is hidden, and the version is still recorded.
  - Nothing qualifies: shows nothing, records the version.
  - `all()` ordering and done flags.
  - `derive()`: setup will show → fresh; agents or templates exist → existing; setup completed earlier → existing.

### 3. Presence status and text (LeoKit)
- New: `Presence/LeoPresenceStatus.swift`.
  - `public enum LeoAlertPermission { allowed, notAllowed, notAsked, alertsOff }`.
  - `public struct LeoPresenceStatus: Equatable { isToggleOn, permission, isAway, connected: [LeoHostID], claimed: Set<LeoHostID>, unsupported: Set<LeoHostID> }`.
  - `LeoPresenceStatusText`:
    - `headline(_:)` returns the first reason that applies, in the spec's order 1–5, with the spec's exact strings.
    - `hostRows(_:)` returns holding, ready, or "daemon too old, run `leo update`", with This Mac first.
    - `permissionText(_:)` and `showsOpenSettings(_:)`, which is true only for notAllowed and alertsOff.
- Failing tests, `LeoPresenceStatusTextTests`: one test per headline reason, the per-host rows, and the permission row.

### 4. Permission source (Mac)
- `Presence/LeoNotificationSettingsSource.swift`:
  - Add `func alertPermission() async -> LeoAlertPermission`.
  - `isAlertAuthorized` becomes `permission == .allowed`.
  - Add a static mapping from `(UNAuthorizationStatus, UNNotificationSetting)`. Treat provisional and ephemeral the same as authorized.
- Failing test: `LeoNotificationPermissionTests`, one test per mapping row. Update the presence fakes in `macos/Tests/Leo/LeoPresenceTestSupport.swift` to match.

### 5. Observable presence state (Mac)
- `Presence/LeoPresenceController.swift`:
  - Publish `@Published private(set) var status: LeoPresenceStatus` (the class becomes an `ObservableObject`).
  - Store the full permission, not a Bool.
  - In `finished()`: a successful PUT adds the host to `claimed`. A DELETE, or any failure, removes it. `.unsupported` adds the host to `unsupported`. A success removes it. Hosts that leave `connected` are dropped from both sets.
  - `isAway` = toggle on, allowed, and `LeoPresence.isPresent(inputs)` false.
  - `evaluate()` and `finished()` rebuild `status`.
- Failing tests, `LeoPresenceControllerTests` with the existing `LeoStepClock` and fakes:
  - A PUT succeeds → the host is claimed.
  - The client throws `.unsupported` → the host is listed as unsupported.
  - Idle past the threshold → away, and claimed empties after the DELETE.
  - A permission change after `refreshAuthorization()` reaches `status`.

### 6. Attention toggle cleanup (Mac)
- `Attention/LeoAttentionController.swift`:
  - `enable()` returns the granted Bool.
  - Delete `deniedInstructionsShownKey` and the `showDeniedInstructions` init parameter.
- `LeoRuntime.swift:309`: update the init call. `onEnabledChange` also calls `presence.refreshAuthorization()`, so the permission row updates right after the prompt.
- `LeoRuntime+Attention.swift`: delete `presentAttentionNotificationSettings` and `presentNotificationsDeniedInstructions`.
- Failing test: `LeoAttentionControllerTests`. A denied `enable()` returns false, leaves the toggle off, and shows no alert. Remove any test of the old one-shot alert.

### 7. Notifications pane model (Mac)
- New: `Settings/Notifications/LeoNotificationsSettingsModel.swift` (ObservableObject).
  - Init takes the attention controller (through its existing `LeoNotificationPosting` seam), the presence `status` publisher, and an `openURL` closure.
  - `setEnabled(_:)` sets `isRequesting` while `enable()` runs.
  - `openSystemSettings()` builds `x-apple.systempreferences:com.apple.Notifications-Settings.extension?id=<Bundle.main.bundleIdentifier>`.
- Failing tests, `LeoNotificationsSettingsModelTests`:
  - Toggle on, granted → on, permission Allowed.
  - Toggle on, denied → springs back off, Not allowed, Open System Settings offered.
  - Toggle off → `disable()` runs.
  - Not asked yet → no button.

### 8. Pane UI and sidebar wiring (Mac)
- New: `Settings/Notifications/LeoNotificationsSettingsView.swift`. A grouped `Form` modelled on `LeoGeneralSettingsView`, with three sections laid out as in the mockups. The footer text is verbatim from the spec.
- Touch:
  - `LeoSettingsTab.notifications`. `usesMachineTarget` is false.
  - `LeoSettingsSidebarItem.notifications`. `machine` is nil. `resolve()` must stop mapping every non-machine item to `.plugins` (currently `item == .general ? .general : .plugins`).
  - `LeoSettingsEntry.notifications`.
  - Sidebar "App" section: add the row after General (symbol `bell.badge`).
  - `LeoSettingsDetailView.page`.
  - `LeoSettingsWindowController`: a new init parameter for the pane model, and a "Notifications" case in `syncTitle`.
  - The `LeoRuntime.settingsWindow` construction (`LeoRuntime.swift:63`).
- Failing tests:
  - `LeoSettingsSidebarItemTests`: resolve(.notifications) gives tab `.notifications` and host nil.
  - `LeoSettingsWindowEntryTests`: the `.notifications` entry lands on that item.

### 9. Menu item (Mac)
- `Integration/LeoAgentMenuActions.swift:125`: `showLeoAgentNotificationSettings` calls `leoRuntime?.settingsWindow.show(.notifications)`. The XIB item (`MainMenu.xib:923`) is unchanged.
- No new unit test, since this is wiring. The live check is in step 12.

### 10. What's New controller and sheet (Mac)
- New, in `macos/Sources/Features/Leo/WhatsNew/`:
  - `LeoWhatsNewCard`: id, introducedIn, symbol, title, body, `action: (label, () async -> Bool)?`, `isSatisfied: (() -> Bool)?`.
  - `LeoWhatsNewRegistry`: the first card, `iphone.slash`, with the copy verbatim from the spec, `introducedIn: "0.41.4"` (see Q1). Its action is `enable()`. It is satisfied when the toggle is on and permission is `.allowed`.
  - `LeoWhatsNewStore`: the `leo.whatsNew.lastSeenVersion` defaults key.
  - `LeoWhatsNewController`: init takes the store, the current version (from `CFBundleShortVersionString`), the registry and a presenter.
  - `LeoWhatsNewSheet`: SwiftUI, layout B compact list. Each card is idle, running, done (checkmark), or needs permission (the step-7 permission row and button).
- Launch: `LeoSetupController` reports one `LeoInstallKind` to the What's New controller, using the inputs it already has at `evaluateTrigger` (about `LeoSetupController.swift:82-99`). After that, What's New runs `launch()` and records the version. It shows the sheet only when setup is not showing, on `TerminalController.preferredParent?.window`, after that window exists.
- Help ▸ What's New…:
  - New XIB item in the Help menu (`MainMenu.xib:1239`).
  - New `@IBAction showLeoWhatsNew:` in `AppDelegate`.
  - Calls `controller.showAll()`.
- Failing tests, `LeoWhatsNewControllerTests` with a fake presenter and in-memory defaults:
  - Existing install with an unsatisfied card → presented once, version recorded.
  - Relaunch → not presented.
  - Fresh install → not presented, version recorded.
  - `showAll` → every card, satisfied cards marked done.
  - A card action granted → done. Denied → needs permission.

### 11. Snapshots (Mac)
- Extend `macos/Tests/Leo/LeoSettingsSnapshots.swift` (gated by `LEO_SETTINGS_SNAPSHOTS`).
  - The pane in five states: off, denied, alerts-off, held with mixed hosts, and away.
  - The sheet with one card in idle and done states.
  - Each in light and dark.
- Inspect every PNG against the mockups before posting any.

### 12. Live E2E on an isolated leo 0.97.0 daemon (orchestrator gate)
- Follow memory `isolated-leo-daemon-recipe`:
  - Run the daemon with `-c`, a scratch cwd, `TMUX_TMPDIR`, and a short socket path.
  - Use a debug app with its own bundle id.
  - Capture with Peekaboo `--capture-engine cg`.
  - Screenshot focus before any keystroke (`debug-app-keystroke-safety`).
- Pane, captured in each state:
  - Off.
  - Toggle on, permission granted → Held.
  - Idle 120 s → Paused.
  - Denied via `tccutil reset`, or alerts off in System Settings → button shown. Click it and confirm it lands on Leo's entry.
  - A second, pre-0.97 daemon → "daemon too old".
- Agents ▸ Agent Notifications… opens the pane.
- Sheet:
  - Light and dark, on launch: seed `defaults write <debug bundle id> leo.whatsNew.lastSeenVersion 0.41.3`. Needs Q2 if the debug version isn't ≥ 0.41.4.
  - Help ▸ What's New…, and the card action end to end.
- Relaunch → no sheet.

### 13. Integration gate
- Full LeoKit `swift test` and lint.
- Full Mac suite run serially (`-parallel-testing-enabled NO`), under `heavy`, in the background.
- Fresh-context `review` dispatch.
- Clean up DerivedData.

## Gotchas
- MemberImportVisibility is on in both LeoKit and the app: every Mac file that uses LeoKit members needs its own `import LeoKit`.
- New LeoKit types need `public` and must pass `swiftlint --strict` there. CI fails on it (memory `ci-lints-leokit`).
- Run the full Mac suite serially. Concurrent runs share debug defaults.
- Debug builds use another bundle id: the deep link and TCC permission are per bundle id. Verify the deep link on a release build, as the spec's risk note says.
- No `queue: .main` defaults observers and no defaults writes under locks (quit-deadlock lesson). Push changes through the publisher.
- XIB edits: keep selector names in sync with the `@IBAction`.

## Risks
- R1: An unsupported daemon is only found out when a PUT is attempted. With the toggle off, or while away, no PUT goes out, so "needs leo 0.97.0" and the per-host "daemon too old" row can't show until the first claim attempt. The fix (probe on connect) is outside the spec; see Q3.
- R2: If `introducedIn` doesn't match the version that actually ships, the card never shows.
- R3: If the daemon never comes up, setup never decides, so What's New on a pending-state install waits indefinitely (see Q4).
- R4: Release builds set the version through the leo-build `version.sh`. Tip and debug versions may not parse; step 1 returns nil, and then nothing shows.

## Open questions
- Q1: The release number for the first card. The plan assumes 0.41.4.
- Q2: May the E2E use a DEBUG-only version override (in the style of `LEO_FORCE_ONBOARDING`), or must it use a release build? Debug `MARKETING_VERSION` is 0.1.
- Q3: Accept R1 as is, or have the controller probe presence support at connect time?
- Q4: Setup skipped on an earlier launch: existing install? The spec only says "completed earlier". The plan treats `state != .pending` at launch as existing.

## Orchestrator resolutions (2026-12-14)
- Q1: The first card is `introducedIn: "0.41.4"`, the next Mac release.
- Q2: Yes. A DEBUG-only `LEO_APP_VERSION_OVERRIDE` env var (styled after `LEO_FORCE_ONBOARDING`) may override the current version for the E2E. Compile it out of release builds.
- Q3: Fix R1 with a probe. When a host connects, the presence controller sends one `GET /api/v1/presence` through the existing daemon client. A 404 (`LeoPresenceError.unsupported`) puts the host in `unsupported` whatever the toggle state, so headline reason 3 and the "daemon too old" row show even with alerts off. This needs a `getPresence` (or `presenceSupported`) client method plus a test in step 5.
- Q4: A setup state other than `.pending` at launch (completed or skipped earlier) counts as an existing install.
