# Settings ▸ Notifications + What's New (Mac)

Status: approved by Evan, 2026-12-14. Mockups: docs/mockups/2026-12-14-notifications-whats-new/ (the pane and What's New **layout B, compact list**, chosen by Evan).
Platform: Mac only. iOS already has a notifications screen (`ios/Leo/Settings/SettingsViewController.swift`). An iOS What's New is a backlog idea.

## Problem

leo-v0.41.3 holds iOS pushes while the user is at the Mac. That hold depends on `leo.attentionNotifications.enabled`, which defaults to off and is only reachable through Agents ▸ Agent Notifications… (an NSAlert sheet). It has no Settings pane and no introduction, so the feature silently did nothing for Evan after he updated. More generally, new features have no way to announce themselves.

## Goals

1. Put every Mac alert setting in Settings, with live status that explains why phone pushes are or aren't being held.
2. Introduce new features once, on the first launch after the update that ships them, with a one-click way to turn them on.

## Non-goals

- Per-kind alert switches. One master switch stays (Evan, 2026-12-14).
- Turning alerts on by default.
- Changing the presence policy (120 s idle, TTL, sleep gate).

## 1. Settings ▸ Notifications pane

This is a new app-local pane in the Settings sidebar's App section, placed after General. It is a grouped `Form` modelled on `LeoGeneralSettingsView`.

**Mac alerts** (toggle, bound to `leo.attentionNotifications.enabled`)
- Turning it on calls `LeoAttentionController.enable()`, which requests authorization. Turning it off calls `disable()`.
- If authorization is denied, the toggle springs back to off. The permission row below then shows the fix, instead of the one-shot NSAlert.
- Footer: "Banners and in-app toasts for agents that need you, chat messages, finished tasks, and handoffs. While on, Leo also holds phone pushes when you're at this Mac."

**macOS permission** (status row)
- It shows one of: Allowed, Not allowed, Not asked yet, or "Alerts turned off in System Settings" (when authorized but `alertSetting != .enabled`).
- When the status is Not allowed or alerts are turned off, an "Open System Settings…" button deep-links to Leo's entry in Notifications settings. "Not asked yet" gets no button: macOS lists Leo there only after Leo has asked, and the toggle does the asking.
- It is re-read whenever the app becomes active, reusing the presence controller's refresh.

**Phone pushes** (live status, read-only)
- Overall line, picking the first reason that applies:
  1. "Not held: Mac alerts are off"
  2. "Not held: macOS isn't allowing Leo's notifications"
  3. "Not held: no machine supports it yet (needs leo 0.97.0)"
  4. "Paused: you're away (idle, locked, or asleep)"
  5. "Held while you're at this Mac"
- A per-machine list of connected machines. Each row is either "holding", "ready", or "daemon too old, run `leo update`" (from `LeoPresenceError.unsupported`).
- Driving this needs observable presence state. The controller publishes a value-type `LeoPresenceStatus` snapshot: the toggle, authorization, away/present, the per-host claimed set and the per-host unsupported set. The pane renders it. The status-to-text derivation is a pure function with unit tests.

**Menu item:** Agents ▸ Agent Notifications… now opens Settings ▸ Notifications. The NSAlert flow and `deniedInstructionsShown` are removed.

## 2. What's New sheet

**Cards:** defined in code as a registry of `LeoWhatsNewCard` values: id, `introducedIn` (app version), SF Symbol, title, body, an optional action (label + closure) and an optional `isSatisfied` check.

**When it shows**, on launch once the main window is up, never over first-run setup:
- `leo.whatsNew.lastSeenVersion` is unset and this is a fresh install (first-run setup will show, or has completed or been skipped in this same launch): store the current version and show nothing.
- It is unset on an existing install (agents or templates exist, or setup was completed earlier): treat the last-seen version as `0.41.3`.
- Otherwise, pick the cards with `introducedIn > lastSeen` whose `isSatisfied` is false. If any remain, show the sheet.
- Always store the current version afterwards. A sheet with no qualifying cards stays hidden, and the version is still recorded.
- Versions are compared numerically by component (0.41.10 > 0.41.9). Unit tests cover that comparison and the card selection.

**Sheet:** a sheet on the frontmost main window containing a title ("What's new in Leo 0.41.x"), a stack of cards, and a Done button. A card's action runs in place. On success the card shows a checkmark. When the action needs macOS permission, the card follows the same flow as the toggle.

**Help ▸ What's New…** reopens it with all cards, newest first. Satisfied cards show as done instead of hidden.

**First card**, introduced in the next release:
- Symbol: `iphone.slash`
- Title: "Your phone stays quiet while you're at your Mac"
- Body: "When you're active here, Leo holds pushes to the iPhone app and shows alerts on the Mac instead. Needs Mac alerts on."
- Action: "Turn On Mac Alerts", which runs `enable()`.
- `isSatisfied`: toggle on and authorized.

## Testing

- Unit tests:
  - Version comparison.
  - Card selection: fresh install, existing install with no stored version, upgrade, satisfied cards.
  - Status derivation, one test per reason, with per-host rows.
  - The pane's toggle path, through the existing `LeoNotificationPosting` and settings-source seams.
- Snapshot or screenshot checks of the pane in each status, and of the sheet in light and dark mode. Done means watching it live on an isolated 0.97.0 daemon.

## Open risks

- Debug builds use another bundle id, so the System Settings deep link and authorization differ from release builds. Verify the deep link on a release build.
