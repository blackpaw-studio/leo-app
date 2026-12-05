

## D-647 · 2026-10-29 · Global Hide Subagents flag with per-agent exceptions
Context: B-331 (runner call).
Chose: Global hidesSubagents flag plus per-agent exceptions; Hide Subagents clears the exceptions
Why: Calm; agent decides persistence
Commit: 0ce86a7d5
Veto: [ ]

## D-648 · 2026-10-29 · View ▸ Hide/Show Subagents on ⌥⌘S
Context: B-331 (runner call).
Chose: View ▸ Hide/Show Subagents on ⌥⌘S, no Ghostty or xib clash
Why: Keyboard-first; agent decides shortcut
Commit: 0ce86a7d5
Veto: [ ]

## D-649 · 2026-10-29 · Chevron on the name line; running count only when collapsed
Context: B-331 (runner call).
Chose: Chevron at trailing end of the name line; count only when collapsed and above 0, .running only
Why: Mac-native; never invents daemon state
Commit: 0ce86a7d5
Veto: [ ]

## D-650 · 2026-10-29 · Collapsing moves a hidden dispatch selection to its agent
Context: B-331 (runner call).
Chose: Collapse moves a hidden dispatch selection to its agent
Why: Mac-native
Commit: 0ce86a7d5
Veto: [ ]

## D-651 · 2026-10-29 · No ←/→ or ⌥-click disclosure handling
Context: B-331 (runner call).
Chose: No ←/→ or ⌥-click handling
Why: scope: not in the acceptance criteria
Commit: 0ce86a7d5
Veto: [ ]

## D-652 · 2026-10-29 · B-331 is Mac only; iOS is Out
Context: B-331 (runner call).
Chose: B-331 is Mac only; iOS is Out
Why: Mac+iOS parity rule
Commit: 0ce86a7d5
Veto: [ ]

## D-653 · 2026-11-05 · Minimal Zig export for binding-for-action lookup
Context: B-334 (runner call).
Chose: Keep the minimal Zig C export `ghostty_config_key_is_binding_for_action` instead of a Swift-only workaround
Why: AUTONOMY (Zig minimal) + VISION (menu keys reflect real keybinds)
Commit: 8b05121bb, 3d2b0d723, 79e5696fe, fe9df3739
Veto: [ ]

## D-654 · 2026-11-05 · Chained and leader bindings count as not this action
Context: B-334 (runner call).
Chose: Treat chained and leader bindings as "not this action" for Edit ▸ Copy/Paste
Why: VISION (no shortcut beats a wrong or shared one)
Commit: 8b05121bb, 3d2b0d723, 79e5696fe, fe9df3739
Veto: [ ]

## D-655 · 2026-11-05 · B-334 is Mac only
Context: B-334 (runner call).
Chose: Mac only: iOS has no Edit-menu key equivalents
Why: Mac/iOS parity rule
Commit: 8b05121bb, 3d2b0d723, 79e5696fe, fe9df3739
Veto: [ ]

## D-656 · 2026-11-05 · Managed web API via `leo web enable`, not Swift YAML edits
Context: B-339 (runner call).
Chose: Use the daemon's own `leo web enable --bind 127.0.0.1 --graceful` instead of editing YAML in Swift
Why: Everything through Leo; app-side fix lands without a daemon change
Commit: 736a17d24, ab3711f77, 59e4a3761, 2999f9341
Veto: [ ]

## D-657 · 2026-11-05 · Graceful restart at launch to turn on the web API
Context: B-339 (runner call).
Chose: Restart with a graceful drain at launch, after `restartIfUpdated()`; on drain timeout or failure show a notice
Why: Agent tools must reach the daemon
Commit: 736a17d24, ab3711f77, 59e4a3761, 2999f9341
Veto: [ ]

## D-658 · 2026-11-05 · Only touch an unambiguous managed leo.yaml
Context: B-339 (runner call).
Chose: Act only on a regular-file `~/.leo/leo.yaml` with no top-level `web` key and the managed marker; skip anything ambiguous
Why: Security: loopback only, never clobber user config
Commit: 736a17d24, ab3711f77, 59e4a3761, 2999f9341
Veto: [ ]

## D-659 · 2026-11-05 · B-339 is Mac only
Context: B-339 (runner call).
Chose: Mac only; the bundled daemon is a Mac app concern
Why: Mac/iOS parity rule
Commit: 736a17d24, ab3711f77, 59e4a3761, 2999f9341
Veto: [ ]

## D-660 · 2026-11-05 · Daemon default requested from the leo agent
Context: B-339 (runner call).
Chose: Ask the `leo` agent (non-blocking) to seed loopback `web` in the default config for managed installs
Why: AUTONOMY (messaging leo is agent-decides)
Commit: 736a17d24, ab3711f77, 59e4a3761, 2999f9341
Veto: [ ]

## D-661 · 2026-11-05 · session_missing worded in LeoKit for Mac and iOS
Context: B-340 (runner call).
Chose: Word `session_missing` in LeoKit (LeoAgentMover), so Mac and iOS both get it with no UI change
Why: Mac/iOS parity rule
Commit: d74ccc2bc, ba91e697d
Veto: [ ]

## D-662 · 2026-11-05 · Fresh-session move deferred to the daemon contract
Context: B-340 (runner call).
Chose: Defer "Move with a fresh session" until the daemon supports it; contract request sent to the leo agent
Why: Never invent a state the daemon didn't report
Commit: d74ccc2bc, ba91e697d
Veto: [ ]

## D-663 · 2026-11-05 · No Force offer for a stale-transcript move
Context: B-340 (runner call).
Chose: A stale-transcript move shows a plain message with no Force offer
Why: Calm, plain failures
Commit: d74ccc2bc, ba91e697d
Veto: [ ]

## D-664 · 2026-11-05 · Swift-side placement insert, validated by leo
Context: B-341 (runner call).
Chose: Swift inserts the missing placement line (validated via `leo config show` on a temp copy, atomic replace) since no leo CLI sets this key — deliberate exception to D-656 for this key only
Why: Swift under macos/ is agent-decides; never clobber user-authored config
Commit: d60cdfbcd, 1dd5672dc, 9380313e1
Veto: [ ]

## D-665 · 2026-11-05 · Skip follower configs
Context: B-341 (runner call).
Chose: Skip configs with a top-level `follow:`, since an explicit placement may come from the lead
Why: An explicit user value wins
Commit: d60cdfbcd, 1dd5672dc, 9380313e1
Veto: [ ]

## D-666 · 2026-11-05 · Placement migration fails quietly
Context: B-341 (runner call).
Chose: Migration failures only log, no notice; the old pane behaviour stays
Why: Sidebar is the navigation; calm by default
Commit: d60cdfbcd, 1dd5672dc, 9380313e1
Veto: [ ]

## D-667 · 2026-11-05 · Placement block position
Context: B-341 (runner call).
Chose: With no `defaults` key, insert the block before the first top-level key
Why: Never clobber user-authored config
Commit: d60cdfbcd, 1dd5672dc, 9380313e1
Veto: [ ]

## D-668 · 2026-11-05 · Skip ambiguous YAML
Context: B-341 (runner call).
Chose: Skip on anchors/aliases at a scanned level and on compact sequences
Why: Never clobber user-authored config
Commit: d60cdfbcd, 1dd5672dc, 9380313e1
Veto: [ ]

## D-669 · 2026-11-05 · One restart per launch covers both
Context: B-341 (runner call).
Chose: Run after `restartIfUpdated()` and before `ensureWebAPI()`, no restart of its own (daemon reads leo.yaml per dispatch)
Why: D-657
Commit: d60cdfbcd, 1dd5672dc, 9380313e1
Veto: [ ]

## D-670 · 2026-11-05 · B-341 is Mac only
Context: B-341 (runner call).
Chose: Mac only
Why: Mac/iOS parity rule (D-659)
Commit: d60cdfbcd, 1dd5672dc, 9380313e1
Veto: [ ]

## D-671 · 2026-11-05 · Chat image sizing shared in LeoKit, Mac and iOS
Context: B-343 (runner call).
Chose: Fix on both platforms; the sizing rule lives in LeoKit `LeoChatImageLayout`, each app keeps only its image view
Why: Mac/iOS parity rule
Commit: 56ccb4ab0, a82a2ec8e, 1422127bc
Veto: [ ]

## D-672 · 2026-11-05 · Tall chat images crop to a readable width
Context: B-343 (runner call).
Chose: Tall images crop aspect-fill (like iMessage) to a frame at least 200 pt wide; tapping opens the full image
Why: Bug fixes are agent-decides; Mac-native feel
Commit: 56ccb4ab0, a82a2ec8e, 1422127bc
Veto: [ ]

## D-673 · 2026-11-05 · Size chat images from original pixels
Context: B-343 (runner call).
Chose: iOS sizes chat images from the original file's pixel dimensions, not the thumbnail
Why: Bug fix
Commit: 56ccb4ab0, a82a2ec8e, 1422127bc
Veto: [ ]

## D-674 · 2026-11-05 · B-345 is Mac only
Context: B-345 (runner call).
Chose: Mac only (iOS has no sidebar rows)
Why: Mac/iOS parity rule
Commit: 2ba773d59
Veto: [ ]

## D-675 · 2026-11-05 · Chevron click exclusion capped at its own line
Context: B-345 (runner call).
Chose: The subagent chevron stays the disclosure control; its trailing click exclusion is capped at the name line so the rest of the row selects on one click
Why: D-651; the sidebar is the navigation
Commit: 2ba773d59
Veto: [ ]

## D-676 · 2026-11-05 · B-347 is iOS only
Context: B-347 (runner call).
Chose: iOS only: Mac has its own guard and shared LeoChatUnreadCounts already exempts the on-screen chat
Why: Mac/iOS parity rule; bug fixes are agent-decides
Commit: e64610753, 8a3393dab, db5c8be6b, 0413bde9c
Veto: [ ]

## D-677 · 2026-11-05 · Viewing = on screen and foregrounded
Context: B-347 (runner call).
Chose: "Viewing" means the chat is on screen and the app is foregrounded; a backgrounded badge is correct
Why: Calm, attention-driven
Commit: e64610753, 8a3393dab, db5c8be6b, 0413bde9c
Veto: [ ]

## D-678 · 2026-11-06 · B-346 is Mac only
Context: B-346 (runner call).
Chose: Mac only; iOS is Out and has its own share sheet
Why: Mac/iOS parity rule
Commit: 12a26cf2e, 8c86a5073, bcdaca1ea, 1391a1bda
Veto: [ ]

## D-679 · 2026-11-06 · Name collisions on attachment save
Context: B-346 (runner call).
Chose: A drop onto a taken name keeps both (reuses B-279); Download to… replaces only after the save panel confirms
Why: Agent-decides UX
Commit: 12a26cf2e, 8c86a5073, bcdaca1ea, 1391a1bda
Veto: [ ]

## D-680 · 2026-11-06 · Download to… menu placement
Context: B-346 (runner call).
Chose: "Download to…" sits under a divider in both the image and file-chip context menus
Why: Mac-native HIG
Commit: 12a26cf2e, 8c86a5073, bcdaca1ea, 1391a1bda
Veto: [ ]

## D-681 · 2026-11-06 · Save panel default folder
Context: B-346 (runner call).
Chose: The save panel leaves directoryURL unset (system remembers the last folder)
Why: Agent-decides UX
Commit: 12a26cf2e, 8c86a5073, bcdaca1ea, 1391a1bda
Veto: [ ]

## D-682 · 2026-11-06 · Attachment drag image
Context: B-346 (runner call).
Chose: The drag image is the scaled image, or the file icon for chips
Why: Agent-decides UX
Commit: 12a26cf2e, 8c86a5073, bcdaca1ea, 1391a1bda
Veto: [ ]

## D-683 · 2026-11-06 · AppKit drag bridge for chat attachments
Context: B-346 (runner call).
Chose: Drag via an AppKit overlay bridge modelled on SurfaceDragSource
Why: Mac-native; safer default, verified in the debug GUI
Commit: 12a26cf2e, 8c86a5073, bcdaca1ea, 1391a1bda
Veto: [ ]

## D-684 · 2026-11-06 · Attachment downloads pin the source machine
Context: B-346 (runner call).
Chose: Download from the machine fixed at drag/click start, reusing the chat download cache
Why: P3 Local = remote
Commit: 12a26cf2e, 8c86a5073, bcdaca1ea, 1391a1bda
Veto: [ ]

## D-685 · 2026-11-06 · B-342 is iOS only, gallery in LeoKit
Context: B-342 (runner call).
Chose: iOS only; the gallery helper lives in LeoKit so Mac can reuse it later
Why: Out; shared logic in LeoKit (AGENTS.md)
Commit: 2bab3994b, 4da8b4da9, 4949276a3
Veto: [ ]

## D-686 · 2026-11-06 · Photos-style chat image viewer
Context: B-342 (runner call).
Chose: Paging UIPageViewController with pinch/double-tap zoom, drag-down dismiss, close button and an "N of M" label
Why: Mobile-first, native UX
Commit: 2bab3994b, 4da8b4da9, 4949276a3
Veto: [ ]

## D-687 · 2026-11-06 · Viewer keeps the chat counted as viewing
Context: B-342 (runner call).
Chose: Present .overFullScreen so the chat stays "viewing" while the viewer is up
Why: D-676/D-677
Commit: 2bab3994b, 4da8b4da9, 4949276a3
Veto: [ ]

## D-688 · 2026-11-06 · Viewer shows uncropped originals
Context: B-342 (runner call).
Chose: The viewer shows the full uncropped original, aspect-fit
Why: D-671–D-673
Commit: 2bab3994b, 4da8b4da9, 4949276a3
Veto: [ ]

## D-689 · 2026-11-06 · Viewer pages images only
Context: B-342 (runner call).
Chose: "of N" counts only the message's images; non-image files keep Quick Look
Why: Agent-decides UX
Commit: 2bab3994b, 4da8b4da9, 4949276a3
Veto: [ ]

## D-690 · 2026-11-06 · Loading and failure inside the viewer
Context: B-342 (runner call).
Chose: Not-yet-loaded or failed images open the viewer with a spinner or a reason plus Try Again, replacing the "Couldn't Open" alert for images
Why: Calm; agent-decides UX
Commit: 2bab3994b, 4da8b4da9, 4949276a3
Veto: [ ]

## D-691 · 2026-11-06 · Viewer decode cap 4096 px
Context: B-342 (runner call).
Chose: Decode with ImageIO, longest side capped at 4096 px
Why: Memory bound
Commit: 2bab3994b, 4da8b4da9, 4949276a3
Veto: [ ]

## D-692 · 2026-11-06 · Answer to B-348: Mac test fixtures create NSWindow without…
Context: B-348 (Mac test fixtures create NSWindow without `isReleasedWhenClosed =…) blocked question
Chose: accept your recommendation (land it as is)
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-693 · 2026-11-06 · Answer to B-349: the update badge is weird now with the sidebar
Context: B-349 (the update badge is weird now with the sidebar) blocked question
Chose: retry
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-694 · 2026-11-06 · Answer to B-353: the time elapsed in the bar at the top is not updated…
Context: B-353 (the time elapsed in the bar at the top is not updated frequently…) blocked question
Chose: retry
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-695 · 2026-11-06 · Answer to B-354: this green is way too intense (Image #2)
Context: B-354 (this green is way too intense (Image #2)) blocked question
Chose: retry
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-696 · 2026-11-06 · B-349: Pill moves from a titlebar accessory to a native trailing toolbar item (.leoUpdate), left 
Chose: Pill moves from a titlebar accessory to a native trailing toolbar item (.leoUpdate), left of "⋯"; corner overlay stays off for agent windows — P1
Item: B-349 · the update badge is weird now with the sidebar
Commit: 486bf611d, 0df90da27
Veto: [ ]

## D-697 · 2026-11-06 · B-349: Narrow-width give-way order: subtitle, then pill, then title, then "⋯"; "Check for Updates
Chose: Narrow-width give-way order: subtitle, then pill, then title, then "⋯"; "Check for Updates…" stays in the app menu — P2
Item: B-349 · the update badge is weird now with the sidebar
Commit: 486bf611d, 0df90da27
Veto: [ ]

## D-698 · 2026-11-06 · B-349: Mac only; iOS has no Sparkle pill
Chose: Mac only; iOS has no Sparkle pill
Item: B-349 · the update badge is weird now with the sidebar
Commit: 486bf611d, 0df90da27
Veto: [ ]

## D-699 · 2026-11-06 · B-349: Pill width is measured (fittingSize + 10, 200 fallback) and re-measured on every state cha
Chose: Pill width is measured (fittingSize + 10, 200 fallback) and re-measured on every state change
Item: B-349 · the update badge is weird now with the sidebar
Commit: 486bf611d, 0df90da27
Veto: [ ]

## D-700 · 2026-11-06 · B-349: DEBUG-only LEO_UPDATE_FIXTURE env seam (compiled out of release) and LeoAgentToolbar.hides
Chose: DEBUG-only LEO_UPDATE_FIXTURE env seam (compiled out of release) and LeoAgentToolbar.hidesItemsInPlace test seam
Item: B-349 · the update badge is weird now with the sidebar
Commit: 486bf611d, 0df90da27
Veto: [ ]

## D-701 · 2026-11-06 · B-353: Mac only: iOS drives its own clock in AgentsViewController; the tick policy lives in LeoKi
Chose: Mac only: iOS drives its own clock in AgentsViewController; the tick policy lives in LeoKit if iOS wants it later — P1/P2
Item: B-353 · the time elapsed in the bar at the top is not updated frequently…
Commit: 07299f8c9
Veto: [ ]

## D-702 · 2026-11-06 · B-353: The Tasks popover and the sidebar row share the capsule's tick schedule (same durations, s
Chose: The Tasks popover and the sidebar row share the capsule's tick schedule (same durations, same staleness) — P2
Item: B-353 · the time elapsed in the bar at the top is not updated frequently…
Commit: 07299f8c9
Veto: [ ]

## D-703 · 2026-11-06 · B-353: New LeoTaskTick (LeoKit) ticks on a whole-second grid while any visible duration is under 
Chose: New LeoTaskTick (LeoKit) ticks on a whole-second grid while any visible duration is under a minute, else a coarse 15 s grid — P2 calm/steady status
Item: B-353 · the time elapsed in the bar at the top is not updated frequently…
Commit: 07299f8c9
Veto: [ ]

## D-704 · 2026-11-06 · B-354: Mac only (iOS has no task bar)
Chose: Mac only (iOS has no task bar) — P1
Item: B-354 · this green is way too intense (Image #2)
Commit: 7edc407da
Veto: [ ]

## D-705 · 2026-11-06 · B-354: Only the done bar's fill is softened; the checkmark glyph, popover and sidebar tints keep 
Chose: Only the done bar's fill is softened; the checkmark glyph, popover and sidebar tints keep full green — P2
Item: B-354 · this green is way too intense (Image #2)
Commit: 7edc407da
Veto: [ ]

## D-706 · 2026-11-06 · B-354: Done-bar opacity 0.55
Chose: Done-bar opacity 0.55 — P2
Item: B-354 · this green is way too intense (Image #2)
Commit: 7edc407da
Veto: [ ]

## D-707 · 2026-11-06 · B-348: Mac only (AppKit test fixtures); flag-line idiom (isReleasedWhenClosed = false per fixture
Chose: Mac only (AppKit test fixtures); flag-line idiom (isReleasedWhenClosed = false per fixture) rather than a makeTestWindow helper — test infrastructure is agent-decides
Item: B-348 · Mac test fixtures create NSWindow without `isReleasedWhenClosed =…
Commit: 5cfe63596, 1d03ef3ac, ac8ce9d31
Veto: [ ]

## D-708 · 2026-11-06 · B-348: Reused the shelved fix by cherry-pick, per the owner's answer (D-692)
Chose: Reused the shelved fix by cherry-pick, per the owner's answer (D-692)
Item: B-348 · Mac test fixtures create NSWindow without `isReleasedWhenClosed =…
Commit: 5cfe63596, 1d03ef3ac, ac8ce9d31
Veto: [ ]

## D-709 · 2026-11-06 · B-355: Fix the app, not just the tests: each image paste gets its own leo-paste-<uuid>/ temp dire
Chose: Fix the app, not just the tests: each image paste gets its own leo-paste-<uuid>/ temp directory; temp base injectable (LeoTerminalFileDropDependencies.temporaryDirectory); remote scratch name unchanged — P3
Item: B-355 · LeoRuntimeFileDropTests fails and aborts the Mac test host
Commit: 513ac9c8d, 50fc4c72c
Veto: [ ]

## D-710 · 2026-11-06 · B-355: Suite hardening: try #require on first insert, throwing makeAccess, 10 s ceiling on the tw
Chose: Suite hardening: try #require on first insert, throwing makeAccess, 10 s ceiling on the two SFTP-backed waits, @MainActor State — test infrastructure
Item: B-355 · LeoRuntimeFileDropTests fails and aborts the Mac test host
Commit: 513ac9c8d, 50fc4c72c
Veto: [ ]

## D-711 · 2026-11-06 · B-355: Mac only: image paste is Mac-only, LeoKit untouched
Chose: Mac only: image paste is Mac-only, LeoKit untouched
Item: B-355 · LeoRuntimeFileDropTests fails and aborts the Mac test host
Commit: 513ac9c8d, 50fc4c72c
Veto: [ ]

## D-712 · 2026-11-08 · B-358: Mac only, since iOS has no split zoom — P1
Chose: Mac only, since iOS has no split zoom — P1
Item: B-358 · Reset-zoom titlebar accessory likely sits low in the unified toolbar
Commit: 2596f13ca
Veto: [ ]

## D-713 · 2026-11-08 · B-358: Native bordered image toolbar item `.leoResetZoom` (before `.leoUpdate` and `.leoMore`) in
Chose: Native bordered image toolbar item `.leoResetZoom` (before `.leoUpdate` and `.leoMore`) in place of the `.right` titlebar accessory; other window styles keep the accessory — P1
Item: B-358 · Reset-zoom titlebar accessory likely sits low in the unified toolbar
Commit: 2596f13ca
Veto: [ ]

## D-714 · 2026-11-08 · B-358: Item uses visibilityPriority .high and never gives way to the activity capsule, since it i
Chose: Item uses visibilityPriority .high and never gives way to the activity capsule, since it is an action — P2
Item: B-358 · Reset-zoom titlebar accessory likely sits low in the unified toolbar
Commit: 2596f13ca
Veto: [ ]

## D-715 · 2026-11-08 · B-363: Scope the task panel to the open thread only, not to the list (iPad regular width hides ot
Chose: Scope the task panel to the open thread only, not to the list (iPad regular width hides other agents' tasks while a thread is open) — P2 calm, attention-driven
Item: B-363 · On iOS, tasks from one agent show in the chat of other agents. A task…
Commit: 71b459eda
Veto: [ ]

## D-716 · 2026-11-08 · B-363: iOS only; the Mac task capsule is already per-agent — repo Mac/iOS rule
Chose: iOS only; the Mac task capsule is already per-agent — repo Mac/iOS rule
Item: B-363 · On iOS, tasks from one agent show in the chat of other agents. A task…
Commit: 71b459eda
Veto: [ ]

## D-717 · 2026-11-08 · B-364: Mac only — the managed daemon exists only in the macOS app, and iOS had no such migration 
Chose: Mac only — the managed daemon exists only in the macOS app, and iOS had no such migration (matches D-670)
Item: B-364 · (cleanup, follow-up to B-341) Bundled leo is now 0.76.0 (PR #335,…
Commit: c2be26f86
Veto: [ ]

## D-718 · 2026-11-08 · B-364: No `PUT /config/defaults` fallback — leo 0.76.0 defaults placement to window, so the app h
Chose: No `PUT /config/defaults` fallback — leo 0.76.0 defaults placement to window, so the app has nothing to set (P2/P4)
Item: B-364 · (cleanup, follow-up to B-341) Bundled leo is now 0.76.0 (PR #335,…
Commit: c2be26f86
Veto: [ ]

## D-719 · 2026-11-08 · B-364: Moved the post-launch sequence into `LeoManagedStartup.runPostLaunchSteps()` so it can be 
Chose: Moved the post-launch sequence into `LeoManagedStartup.runPostLaunchSteps()` so it can be tested, with no behaviour change — test detail
Item: B-364 · (cleanup, follow-up to B-341) Bundled leo is now 0.76.0 (PR #335,…
Commit: c2be26f86
Veto: [ ]

## D-720 · 2026-11-08 · B-365: "Leo Help" retitled along with the three items in the screenshot — P1 (first-party Mac fee
Chose: "Leo Help" retitled along with the three items in the screenshot — P1 (first-party Mac feel)
Item: B-365 · some menu items still reference Ghostty
Commit: f4ae9a545
Veto: [ ]

## D-721 · 2026-11-08 · B-365: Mac only: the menu bar has no iOS equivalent — repo rule
Chose: Mac only: the menu bar has no iOS equivalent — repo rule
Item: B-365 · some menu items still reference Ghostty
Commit: f4ae9a545
Veto: [ ]

## D-722 · 2026-11-08 · B-365: Built the xcframework inside the lane because shared/ predates the B-334 symbol; src/ unto
Chose: Built the xcframework inside the lane because shared/ predates the B-334 symbol; src/ untouched — verify.md
Item: B-365 · some menu items still reference Ghostty
Commit: f4ae9a545
Veto: [ ]

## D-723 · 2026-11-08 · B-369: Mac only: iOS chat thread has no start prompt, so stopped chats already open there — repo 
Chose: Mac only: iOS chat thread has no start prompt, so stopped chats already open there — repo Mac/iOS rule
Item: B-369 · i should be able to view the chat of a stopped agent without the start…
Commit: 168f074d3, aa255f832
Veto: [ ]

## D-724 · 2026-11-08 · B-369: Plain click or Return on a non-running agent shows its chat; no Start sheet, nothing auto-
Chose: Plain click or Return on a non-running agent shows its chat; no Start sheet, nothing auto-starts — P2/P5
Item: B-369 · i should be able to view the chat of a stopped agent without the start…
Commit: 168f074d3, aa255f832
Veto: [ ]

## D-725 · 2026-11-08 · B-369: Slim "<name> isn't running." bar with a Start button above the chat composer ("is starting
Chose: Slim "<name> isn't running." bar with a Start button above the chat composer ("is starting…" while starting) — P2/P5
Item: B-369 · i should be able to view the chat of a stopped agent without the start…
Commit: 168f074d3, aa255f832
Veto: [ ]

## D-726 · 2026-11-08 · B-369: Cmd-click and opt-double-click (new-window terminal) keep the Start sheet, since they need
Chose: Cmd-click and opt-double-click (new-window terminal) keep the Start sheet, since they need a running agent — P1
Item: B-369 · i should be able to view the chat of a stopped agent without the start…
Commit: 168f074d3, aa255f832
Veto: [ ]

## D-727 · 2026-11-08 · B-366: Docs opens the leoterm README (no Leo docs URL exists in the repo; none invented) — P1
Chose: Docs opens the leoterm README (no Leo docs URL exists in the repo; none invented) — P1
Item: B-366 · buttons in the about window link to ghostty repo and docs instead of…
Commit: 3d87c55b0
Veto: [ ]

## D-728 · 2026-11-08 · B-366: Version link opens the leoterm release tag leo-v<version> — P1
Chose: Version link opens the leoterm release tag leo-v<version> — P1
Item: B-366 · buttons in the about window link to ghostty repo and docs instead of…
Commit: 3d87c55b0
Veto: [ ]

## D-729 · 2026-11-08 · B-366: Commit link opens leoterm commits/<sha> — P1
Chose: Commit link opens leoterm commits/<sha> — P1
Item: B-366 · buttons in the about window link to ghostty repo and docs instead of…
Commit: 3d87c55b0
Veto: [ ]

## D-730 · 2026-11-08 · B-366: Mac only; the About window exists only on Mac — repo rule
Chose: Mac only; the About window exists only on Mac — repo rule
Item: B-366 · buttons in the about window link to ghostty repo and docs instead of…
Commit: 3d87c55b0
Veto: [ ]

## D-731 · 2026-11-09 · B-376: Mac only (agent browser is a Mac WKWebView pane) — platform rule
Chose: Mac only (agent browser is a Mac WKWebView pane) — platform rule
Item: B-376 · agent browser can't load hyatt.com (every page blank with an empty…
Commit: b7ce634f9, e8fde9370
Veto: [ ]

## D-732 · 2026-11-09 · B-376: Kept and fixed the page-world console hook (describe only own data properties) instead of removing it or moving it to the LeoAgent world, so browser_console keeps working — P4, bug fix
Chose: Kept and fixed the page-world console hook (describe only own data properties) instead of removing it or moving it to the LeoAgent world, so browser_console keeps working — P4, bug fix
Item: B-376 · agent browser can't load hyatt.com (every page blank with an empty…
Commit: b7ce634f9, e8fde9370
Veto: [ ]

## D-733 · 2026-11-09 · B-376: Left applicationNameForUserAgent alone (UA hypothesis tested irrelevant) — agent-decides
Chose: Left applicationNameForUserAgent alone (UA hypothesis tested irrelevant) — agent-decides
Item: B-376 · agent browser can't load hyatt.com (every page blank with an empty…
Commit: b7ce634f9, e8fde9370
Veto: [ ]

## D-734 · 2026-11-09 · B-377: browser_eval auto-returns a bare expression (with a CSP-safe path) instead of rewording the tool description, which already says "expression or statements" — P4
Chose: browser_eval auto-returns a bare expression (with a CSP-safe path) instead of rewording the tool description, which already says "expression or statements" — P4
Item: B-377 · browser_eval (LeoWKBrowserPage.swift:180) runs its input as a function…
Commit: 7119ca3dd, 025024ab5
Veto: [ ]

## D-735 · 2026-11-09 · B-377: Mac only (agent browser is a Mac WKWebView pane) — platform rule
Chose: Mac only (agent browser is a Mac WKWebView pane) — platform rule
Item: B-377 · browser_eval (LeoWKBrowserPage.swift:180) runs its input as a function…
Commit: 7119ca3dd, 025024ab5
Veto: [ ]

## D-736 · 2026-11-09 · B-368: Mac only (macos/ test code, no iOS counterpart) — AGENTS.md parity rule
Chose: Mac only (macos/ test code, no iOS counterpart) — AGENTS.md parity rule
Item: B-368 · theProbeSurvivesTheSidebarResizingAfterItReported is flaky
Commit: f2c68564b
Veto: [ ]

## D-737 · 2026-11-09 · B-368: Test-helper flake fix — AUTONOMY "agent decides"
Chose: Test-helper flake fix — AUTONOMY "agent decides"
Item: B-368 · theProbeSurvivesTheSidebarResizingAfterItReported is flaky
Commit: f2c68564b
Veto: [ ]

## D-738 · 2026-11-09 · B-378: Fix the retained-view bug in product code, not just the test's wait — AUTONOMY "bug fixes, flake fixes"
Chose: Fix the retained-view bug in product code, not just the test's wait — AUTONOMY "bug fixes, flake fixes"
Item: B-378 · closingTheWindowFreesItsHiddenShells is flaky — failed in the…
Commit: e0daf5ecb
Veto: [ ]

## D-739 · 2026-11-09 · B-378: Mac only (Ghostty surface code in macos/, iOS has no equivalent) — AGENTS.md parity rule
Chose: Mac only (Ghostty surface code in macos/, iOS has no equivalent) — AGENTS.md parity rule
Item: B-378 · closingTheWindowFreesItsHiddenShells is flaky — failed in the…
Commit: e0daf5ecb
Veto: [ ]

## D-740 · 2026-11-09 · B-379: Flake and test-infrastructure fix, no product change — AUTONOMY "agent decides"
Chose: Flake and test-infrastructure fix, no product change — AUTONOMY "agent decides"
Item: B-379 · cancellationClosesConnection is flaky — failed the leo-v0.33.1 release…
Commit: 2f6080e9d
Veto: [ ]

## D-741 · 2026-11-09 · B-379: Mac only — test infra under macos/Tests, nothing in LeoKit or iOS
Chose: Mac only — test infra under macos/Tests, nothing in LeoKit or iOS
Item: B-379 · cancellationClosesConnection is flaky — failed the leo-v0.33.1 release…
Commit: 2f6080e9d
Veto: [ ]

## D-742 · 2026-11-09 · B-379: The 400 ms "cancel returns quickly" assertion stays as it was — it wasn't the reported failure
Chose: The 400 ms "cancel returns quickly" assertion stays as it was — it wasn't the reported failure
Item: B-379 · cancellationClosesConnection is flaky — failed the leo-v0.33.1 release…
Commit: 2f6080e9d
Veto: [ ]

## D-743 · 2026-11-10 · B-381: Mac only: iOS is Out and the filter sits in the Mac presentation, not LeoKit — AGENTS.md platform rule
Chose: Mac only: iOS is Out and the filter sits in the Mac presentation, not LeoKit — AGENTS.md platform rule
Item: B-381 · Working arrows always spin; static determinate pie; hide indeterminate…
Commit: 87e56dcee, 0654c9b32
Veto: [ ]

## D-744 · 2026-11-10 · B-381: Indeterminate task falls back to the row's trailing time, per LeoKit's nil contract — VISION 2 (never invent a state)
Chose: Indeterminate task falls back to the row's trailing time, per LeoKit's nil contract — VISION 2 (never invent a state)
Item: B-381 · Working arrows always spin; static determinate pie; hide indeterminate…
Commit: 87e56dcee, 0654c9b32
Veto: [ ]

## D-745 · 2026-11-10 · B-381: Line-2 task title opens Tasks on every row whose line 2 shows a task; hit area is the text only — VISION 1, accept's own example
Chose: Line-2 task title opens Tasks on every row whose line 2 shows a task; hit area is the text only — VISION 1, accept's own example
Item: B-381 · Working arrows always spin; static determinate pie; hide indeterminate…
Commit: 87e56dcee, 0654c9b32
Veto: [ ]

## D-746 · 2026-11-10 · B-381: Removed the dead indeterminate spinner code from LeoTaskIndicatorView — AUTONOMY agent decides
Chose: Removed the dead indeterminate spinner code from LeoTaskIndicatorView — AUTONOMY agent decides
Item: B-381 · Working arrows always spin; static determinate pie; hide indeterminate…
Commit: 87e56dcee, 0654c9b32
Veto: [ ]

## D-747 · 2026-11-10 · B-381: Rebuilt the GhosttyKit xcframework inside the lane because the shared one was stale (build output, untracked) — AUTONOMY agent decides
Chose: Rebuilt the GhosttyKit xcframework inside the lane because the shared one was stale (build output, untracked) — AUTONOMY agent decides
Item: B-381 · Working arrows always spin; static determinate pie; hide indeterminate…
Commit: 87e56dcee, 0654c9b32
Veto: [ ]

## D-748 · 2026-11-10 · B-381: Left the toolbar capsule's spinner alone — outside the row, not in the accept
Chose: Left the toolbar capsule's spinner alone — outside the row, not in the accept
Item: B-381 · Working arrows always spin; static determinate pie; hide indeterminate…
Commit: 87e56dcee, 0654c9b32
Veto: [ ]

## D-749 · 2026-11-10 · B-387: Merged PR #356 head via --no-ff merge, no cherry-pick — brief principle and B-364 precedent
Chose: Merged PR #356 head via --no-ff merge, no cherry-pick — brief principle and B-364 precedent
Item: B-387 · Land bundled leo daemon bump to 0.81.0 (PR #356)
Commit: 57d20ed25
Veto: [ ]

## D-750 · 2026-11-10 · B-387: Mac only — bundled daemon is a Mac app concern
Chose: Mac only — bundled daemon is a Mac app concern
Item: B-387 · Land bundled leo daemon bump to 0.81.0 (PR #356)
Commit: 57d20ed25
Veto: [ ]

## D-751 · 2026-11-10 · B-389: Fork PRs named bump/leo-* are never closed — AUTONOMY: CI config agent-decides; non-bump PR never touched
Chose: Fork PRs named bump/leo-* are never closed — AUTONOMY: CI config agent-decides; non-bump PR never touched
Item: B-389 · Bundled-leo bump workflow closes the bump PRs it supersedes
Commit: 689c966a9
Veto: [ ]

## D-752 · 2026-11-10 · B-389: Closing never deletes a branch — criteria: "deletes nothing else"
Chose: Closing never deletes a branch — criteria: "deletes nothing else"
Item: B-389 · Bundled-leo bump workflow closes the bump PRs it supersedes
Commit: 689c966a9
Veto: [ ]

## D-753 · 2026-11-10 · B-389: Bump branches without strict X.Y.Z are skipped — conservative; no guessing at versions
Chose: Bump branches without strict X.Y.Z are skipped — conservative; no guessing at versions
Item: B-389 · Bundled-leo bump workflow closes the bump PRs it supersedes
Commit: 689c966a9
Veto: [ ]

## D-754 · 2026-11-10 · B-389: Closing step also runs when the workflow updates an existing PR — idempotent
Chose: Closing step also runs when the workflow updates an existing PR — idempotent
Item: B-389 · Bundled-leo bump workflow closes the bump PRs it supersedes
Commit: 689c966a9
Veto: [ ]

## D-755 · 2026-11-10 · B-389: Platform: CI only, neither Mac nor iOS
Chose: Platform: CI only, neither Mac nor iOS
Item: B-389 · Bundled-leo bump workflow closes the bump PRs it supersedes
Commit: 689c966a9
Veto: [ ]

## D-756 · 2026-11-10 · B-385: Mac only: the agent browser is a Mac WKWebView pane — VISION 1
Chose: Mac only: the agent browser is a Mac WKWebView pane — VISION 1
Item: B-385 · Agent browser blocked by Chase as an unsupported browser — the sign-in…
Commit: 181560144
Veto: [ ]

## D-757 · 2026-11-10 · B-385: Not contradicting D-733: it left the UA alone because it was irrelevant to the hyatt.com blank page (B-376); Chase gating on the Safari version is new evidence — VISION 4
Chose: Not contradicting D-733: it left the UA alone because it was irrelevant to the hyatt.com blank page (B-376); Chase gating on the Safari version is new evidence — VISION 4
Item: B-385 · Agent browser blocked by Chase as an unsupported browser — the sign-in…
Commit: 181560144
Veto: [ ]

## D-758 · 2026-11-10 · B-385: Claim the installed Safari's major.minor (fallback Version/17.0), not a hardcoded constant — VISION 4
Chose: Claim the installed Safari's major.minor (fallback Version/17.0), not a hardcoded constant — VISION 4
Item: B-385 · Agent browser blocked by Chase as an unsupported browser — the sign-in…
Commit: 181560144
Veto: [ ]

## D-759 · 2026-11-10 · B-386: new `browser_user_agent` tool for existing tabs, plus an optional `user_agent` on `browser_tab_new` — explicit semantics, navigate unchanged (VISION 4)
Chose: new `browser_user_agent` tool for existing tabs, plus an optional `user_agent` on `browser_tab_new` — explicit semantics, navigate unchanged (VISION 4)
Item: B-386 · Agents can override the agent browser's user agent per tab
Commit: 3010fcffe 5967f05c0
Veto: [ ]

## D-760 · 2026-11-10 · B-386: empty string or whitespace-only clears; a missing or null `user_agent` fails `invalid_args` — a bare call can't wipe an override
Chose: empty string or whitespace-only clears; a missing or null `user_agent` fails `invalid_args` — a bare call can't wipe an override
Item: B-386 · Agents can override the agent browser's user agent per tab
Commit: 3010fcffe 5967f05c0
Veto: [ ]

## D-761 · 2026-11-10 · B-386: values must be printable ASCII 0x20–0x7E, max 1024 characters — blocks header injection
Chose: values must be printable ASCII 0x20–0x7E, max 1024 characters — blocks header injection
Item: B-386 · Agents can override the agent browser's user agent per tab
Commit: 3010fcffe 5967f05c0
Veto: [ ]

## D-762 · 2026-11-10 · B-386: both actions fail with `user_has_control` while the user drives, like `browser_tab_new`
Chose: both actions fail with `user_has_control` while the user drives, like `browser_tab_new`
Item: B-386 · Agents can override the agent browser's user agent per tab
Commit: 3010fcffe 5967f05c0
Veto: [ ]

## D-763 · 2026-11-10 · B-386: popups inherit the opener's override (only when non-empty) — UA-gated login popups keep working (VISION 4)
Chose: popups inherit the opener's override (only when non-empty) — UA-gated login popups keep working (VISION 4)
Item: B-386 · Agents can override the agent browser's user agent per tab
Commit: 3010fcffe 5967f05c0
Veto: [ ]

## D-764 · 2026-11-10 · B-386: no pane UI indicator and no `user_agent` field in `browser_tabs` — small scope cut
Chose: no pane UI indicator and no `user_agent` field in `browser_tabs` — small scope cut
Item: B-386 · Agents can override the agent browser's user agent per tab
Commit: 3010fcffe 5967f05c0
Veto: [ ]

## D-765 · 2026-11-10 · B-386: the schemas live in this repo, so no daemon change and no `~/.leo/agents/leo` edit — Mac only per D-756 (iOS is Out)
Chose: the schemas live in this repo, so no daemon change and no `~/.leo/agents/leo` edit — Mac only per D-756 (iOS is Out)
Item: B-386 · Agents can override the agent browser's user agent per tab
Commit: 3010fcffe 5967f05c0
Veto: [ ]

## D-766 · 2026-11-10 · B-390: Move the Tasks-popover click from the row's line-2 status text to the activity (spinning) icon; supersedes D-745 per the owner's B-390 report — VISION 1, owner request
Chose: Move the Tasks-popover click from the row's line-2 status text to the activity (spinning) icon; supersedes D-745 per the owner's B-390 report — VISION 1, owner request
Item: B-390 · i dont like that the status text subtitle on the sidebar rows taps to…
Commit: ad8b2707b
Veto: [ ]

## D-767 · 2026-11-10 · B-390: "spinning icon" = the leading state symbol (the trailing indicator was already clickable and is hidden for an indeterminate task) — D-766
Chose: "spinning icon" = the leading state symbol (the trailing indicator was already clickable and is hidden for an indeterminate task) — D-766
Item: B-390 · i dont like that the status text subtitle on the sidebar rows taps to…
Commit: ad8b2707b
Veto: [ ]

## D-768 · 2026-11-10 · B-390: the symbol opens Tasks for any row with a task, succeeded included, to match the Show Tasks VoiceOver condition — D-766
Chose: the symbol opens Tasks for any row with a task, succeeded included, to match the Show Tasks VoiceOver condition — D-766
Item: B-390 · i dont like that the status text subtitle on the sidebar rows taps to…
Commit: ad8b2707b
Veto: [ ]

## D-769 · 2026-11-10 · B-390: trailing indicator, Show Tasks VoiceOver action and indeterminate-task fallback unchanged — D-746
Chose: trailing indicator, Show Tasks VoiceOver action and indeterminate-task fallback unchanged — D-746
Item: B-390 · i dont like that the status text subtitle on the sidebar rows taps to…
Commit: ad8b2707b
Veto: [ ]

## D-770 · 2026-11-10 · B-390: line-2 `.help` tooltip (the B-381 risk) is now plain text with no click route — D-766
Chose: line-2 `.help` tooltip (the B-381 risk) is now plain text with no click route — D-766
Item: B-390 · i dont like that the status text subtitle on the sidebar rows taps to…
Commit: ad8b2707b
Veto: [ ]

## D-771 · 2026-11-10 · B-390: Mac only; iOS has no task-list tap target — VISION 6, repo AGENTS.md
Chose: Mac only; iOS has no task-list tap target — VISION 6, repo AGENTS.md
Item: B-390 · i dont like that the status text subtitle on the sidebar rows taps to…
Commit: ad8b2707b
Veto: [ ]

## D-772 · 2026-11-10 · B-391: Free the queue only on the daemon's existing cancel; no app-side eval timer — VISION 5 (a bounded error path, not a reconnect loop)
Chose: Free the queue only on the daemon's existing cancel; no app-side eval timer — VISION 5 (a bounded error path, not a reconnect loop)
Item: B-391 · Agent browser bridge hangs for good after an async browser_eval whose…
Commit: d6a262e60 a63fc7305
Veto: [ ]

## D-773 · 2026-11-10 · B-391: Fix both the serial gate (any page call that ignores cancellation) and the WebKit page `run` (the actual leak) — AUTONOMY implementation approach
Chose: Fix both the serial gate (any page call that ignores cancellation) and the WebKit page `run` (the actual leak) — AUTONOMY implementation approach
Item: B-391 · Agent browser bridge hangs for good after an async browser_eval whose…
Commit: d6a262e60 a63fc7305
Veto: [ ]

## D-774 · 2026-11-10 · B-391: Mac only: the agent browser is a Mac WKWebView feature; the gate sits in LeoKit but only the Mac uses it, so no iOS backlog item — repo AGENTS.md parity rule
Chose: Mac only: the agent browser is a Mac WKWebView feature; the gate sits in LeoKit but only the Mac uses it, so no iOS backlog item — repo AGENTS.md parity rule
Item: B-391 · Agent browser bridge hangs for good after an async browser_eval whose…
Commit: d6a262e60 a63fc7305
Veto: [ ]

## D-775 · 2026-11-10 · B-391: Added LeoOnce.swift as a shared first-wins helper for the gate and the page `run`; navigation test waits on web-view title/loading state instead of evals — implementer deviations
Chose: Added LeoOnce.swift as a shared first-wins helper for the gate and the page `run`; navigation test waits on web-view title/loading state instead of evals — implementer deviations
Item: B-391 · Agent browser bridge hangs for good after an async browser_eval whose…
Commit: d6a262e60 a63fc7305
Veto: [ ]

## D-776 · 2026-11-14 · Answer to B-014: All hosts at once as sidebar sections
Context: B-014 (All hosts at once as sidebar sections) blocked question
Chose: this is no longer relevant
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-777 · 2026-11-14 · Answer to B-051: Bug — working agents show "Finished" (suspected…
Context: B-051 (Bug — working agents show "Finished" (suspected subagents)) blocked question
Chose: accept your recommendation (hold `working` on non-empty `pending.tasks` (incl)
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-778 · 2026-11-14 · Answer to B-380: did you change behavior so that only the selected…
Context: B-380 (did you change behavior so that only the selected agent's status icon…) blocked question
Chose: drop it
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-779 · 2026-11-14 · B-395: Mac only for now; iOS refusal already shows an alert, iOS stage display deferred (B-396)
Context: B-395 (agent move feedback)
Chose: Mac only for now; iOS refusal already shows an alert, iOS stage display deferred (B-396)
Why: repo Mac/iOS rule
Commit: 9c86be822
Veto: [ ]

## D-780 · 2026-11-14 · B-395: Stage names shown raw, as the daemon reports them
Context: B-395 (agent move feedback)
Chose: Stage names shown raw, as the daemon reports them
Why: VISION 2 (calm, don't invent phases)
Commit: 9c86be822
Veto: [ ]

## D-781 · 2026-11-14 · B-395: No completion banner; the row turns "moved" after refresh
Context: B-395 (agent move feedback)
Chose: No completion banner; the row turns "moved" after refresh
Why: VISION 2
Commit: 9c86be822
Veto: [ ]

## D-782 · 2026-11-14 · B-395: No progress sheet; the row detail line shows the stage
Context: B-395 (agent move feedback)
Chose: No progress sheet; the row detail line shows the stage
Why: avoids a new surface needing a design call
Commit: 9c86be822
Veto: [ ]

## D-783 · 2026-11-14 · B-395: Refusal shown as an NSAlert plus a row-error trace
Context: B-395 (agent move feedback)
Chose: Refusal shown as an NSAlert plus a row-error trace
Why: VISION 1
Commit: 9c86be822
Veto: [ ]

## D-784 · 2026-11-14 · Answer to B-110: Dragging a Leo surface between windows: rows, window…
Context: B-110 (Dragging a Leo surface between windows: rows, window ownership and undo) blocked question
Chose: accept your recommendation (retry next run from that branch with the hard implementer)
Why: the owner's answer
Commit: 61ec5587a 8c20a8ec1 97298b975 a6677ec8f 0345263dc 156175f86 b8bf446b9 62d4b116d 6188d2a81 9e11ff026 fd137a606 64dcb93a1 32844dda5 4a4912ceb 1eee9b5b0 010c44805 e3ed26ed3 2fa263ea6
Veto: n/a (owner)

## D-785 · 2026-11-14 · Answer to B-219: Agents stuck in errored state in the sidebar while…
Context: B-219 (Agents stuck in errored state in the sidebar while working fine) blocked question
Chose: accept your recommendation (send the leo agent the bug report plus a failing Go test spec (TestAgentHookAfterClearStillTransitionsAttention), add three Swift pin tests here, and add no app-side "hide errored while running" rule (would break D-011 and principle 2); you then release+restart the daemon)
Why: the owner's answer
Commit: 3ed071fec f928cc679
Veto: n/a (owner)

## D-786 · 2026-11-14 · Answer to B-143: Replaced launch window lingers in the window list
Context: B-143 (Replaced launch window lingers in the window list) blocked question
Chose: accept your recommendation (resume next run from this lane on the hard implementer)
Why: the owner's answer
Commit: a4a73ce09 9c35501ff 77664703f abd906443 f84187b50 da8d504d4 a3fe1df0d 349a1f91e 1cae9a57b
Veto: n/a (owner)

## D-787 · 2026-11-14 · Answer to B-367: Sometimes when you message the agent in the chat, it…
Context: B-367 (Sometimes when you message the agent in the chat, it doesn't respond…) blocked question
Chose: accept your recommendation (merge it, then reply "B-367: done" so a run checks a chat reply end to end)
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-788 · 2026-11-14 · Answer to B-393: an agent with running tasks shouldnt show as finished…
Context: B-393 (an agent with running tasks shouldnt show as finished in the sidebar) blocked question
Chose: yes — contract sent to the leo agent 2026-11-14; close once the bundled leo includes the pending.tasks hold
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-789 · 2026-11-14 · B-219: Pin tests in LeoKit (Mac + iOS); no UI or reducer change
Chose: Pin tests in LeoKit (Mac + iOS); no UI or reducer change
Why: P3; repo Mac/iOS rule
Commit: 3ed071fec f928cc679
Veto: [ ]

## D-790 · 2026-11-14 · B-219: No app-side "hide errored while running" rule
Chose: No app-side "hide errored while running" rule
Why: P2, D-011, D-785
Commit: 3ed071fec f928cc679
Veto: [ ]

## D-791 · 2026-11-14 · B-219: Third pin: working at the same or an older revision does not clear errored
Chose: Third pin: working at the same or an older revision does not clear errored
Why: P2, D-011
Commit: 3ed071fec f928cc679
Veto: [ ]

## D-792 · 2026-11-14 · B-219: Leo agent still gets the Go test spec; leo PR #327 only partly covers it (sent by the orchestrator 2026-11-14)
Chose: Leo agent still gets the Go test spec; leo PR #327 only partly covers it (sent by the orchestrator 2026-11-14)
Why: AUTONOMY (messaging the leo agent)
Commit: 3ed071fec f928cc679
Veto: [ ]

## D-793 · 2026-11-14 · B-397: "Open Ghostty Config" gets no shortcut, because Ghostty's default open_config binding is also ⌘,
Chose: "Open Ghostty Config" gets no shortcut, because Ghostty's default open_config binding is also ⌘,
Why: P1
Commit: 36cc25719
Veto: [ ]

## D-794 · 2026-11-14 · B-397: ⌘, in a terminal dispatches to Settings… by physical key, as the Window menu does for ⌃Tab (B-059)
Chose: ⌘, in a terminal dispatches to Settings… by physical key, as the Window menu does for ⌃Tab (B-059)
Why: P1
Commit: 36cc25719
Veto: [ ]

## D-795 · 2026-11-14 · B-397: Mac only, since iOS has no app menu
Chose: Mac only, since iOS has no app menu
Why: P1; repo Mac/iOS rule
Commit: 36cc25719
Veto: [ ]

## D-796 · 2026-11-14 · B-110: Ownership moves with the surface; the undo is one guarded "Move Split" action
Chose: Ownership moves with the surface; the undo is one guarded "Move Split" action
Why: P2, P6
Commit: 61ec5587a 8c20a8ec1 97298b975 a6677ec8f 0345263dc 156175f86 b8bf446b9 62d4b116d 6188d2a81 9e11ff026 fd137a606 64dcb93a1 32844dda5 4a4912ceb 1eee9b5b0 010c44805 e3ed26ed3 2fa263ea6
Veto: [ ]

## D-797 · 2026-11-14 · B-110: After a swap in either window, ⌘Z on a cross-window move does nothing, so no shell is freed unasked
Chose: After a swap in either window, ⌘Z on a cross-window move does nothing, so no shell is freed unasked
Why: P2
Commit: 61ec5587a 8c20a8ec1 97298b975 a6677ec8f 0345263dc 156175f86 b8bf446b9 62d4b116d 6188d2a81 9e11ff026 fd137a606 64dcb93a1 32844dda5 4a4912ceb 1eee9b5b0 010c44805 e3ed26ed3 2fa263ea6
Veto: [ ]

## D-798 · 2026-11-14 · B-110: A dropped plain shell becomes the window's row only when that window shows no row and no agent; the row it left is handed on at home (D-190/D-280)
Chose: A dropped plain shell becomes the window's row only when that window shows no row and no agent; the row it left is handed on at home (D-190/D-280)
Why: P6
Commit: 61ec5587a 8c20a8ec1 97298b975 a6677ec8f 0345263dc 156175f86 b8bf446b9 62d4b116d 6188d2a81 9e11ff026 fd137a606 64dcb93a1 32844dda5 4a4912ceb 1eee9b5b0 010c44805 e3ed26ed3 2fa263ea6
Veto: [ ]

## D-799 · 2026-11-14 · B-110: Agents keep tracking through .moved instead of close-and-reattach; a moved dispatch still closes when it ends (B-266 kept)
Chose: Agents keep tracking through .moved instead of close-and-reattach; a moved dispatch still closes when it ends (B-266 kept)
Why: P2/P6
Commit: 61ec5587a 8c20a8ec1 97298b975 a6677ec8f 0345263dc 156175f86 b8bf446b9 62d4b116d 6188d2a81 9e11ff026 fd137a606 64dcb93a1 32844dda5 4a4912ceb 1eee9b5b0 010c44805 e3ed26ed3 2fa263ea6
Veto: [ ]

## D-800 · 2026-11-14 · B-110: A moved agent keeps its attachment generation and placement entry (B-232/B-270)
Chose: A moved agent keeps its attachment generation and placement entry (B-232/B-270)
Why: P2
Commit: 61ec5587a 8c20a8ec1 97298b975 a6677ec8f 0345263dc 156175f86 b8bf446b9 62d4b116d 6188d2a81 9e11ff026 fd137a606 64dcb93a1 32844dda5 4a4912ceb 1eee9b5b0 010c44805 e3ed26ed3 2fa263ea6
Veto: [ ]

## D-801 · 2026-11-14 · B-110: Only two marked hooks in upstream files; no Zig changes
Chose: Only two marked hooks in upstream files; no Zig changes
Why: AUTONOMY (keep Zig minimal)
Commit: 61ec5587a 8c20a8ec1 97298b975 a6677ec8f 0345263dc 156175f86 b8bf446b9 62d4b116d 6188d2a81 9e11ff026 fd137a606 64dcb93a1 32844dda5 4a4912ceb 1eee9b5b0 010c44805 e3ed26ed3 2fa263ea6
Veto: [ ]

## D-802 · 2026-11-14 · B-110: Mac only; cross-window split drag is AppKit window management
Chose: Mac only; cross-window split drag is AppKit window management
Why: Mac/iOS parity rule
Commit: 61ec5587a 8c20a8ec1 97298b975 a6677ec8f 0345263dc 156175f86 b8bf446b9 62d4b116d 6188d2a81 9e11ff026 fd137a606 64dcb93a1 32844dda5 4a4912ceb 1eee9b5b0 010c44805 e3ed26ed3 2fa263ea6
Veto: [ ]

## D-803 · 2026-11-14 · B-110: A handle follows its surface into whichever Leo window holds it (generalizes D-283 for moves only)
Chose: A handle follows its surface into whichever Leo window holds it (generalizes D-283 for moves only)
Why: AUTONOMY
Commit: 61ec5587a 8c20a8ec1 97298b975 a6677ec8f 0345263dc 156175f86 b8bf446b9 62d4b116d 6188d2a81 9e11ff026 fd137a606 64dcb93a1 32844dda5 4a4912ceb 1eee9b5b0 010c44805 e3ed26ed3 2fa263ea6
Veto: [ ]

## D-804 · 2026-11-14 · B-398: Reuse .leoSidebarToggle (always present, first, immovable) instead of a new identifier
Chose: Reuse .leoSidebarToggle (always present, first, immovable) instead of a new identifier
Why: P1, no saved-layout breakage
Commit: 5dc991b4d 7109883b5
Veto: [ ]

## D-805 · 2026-11-14 · B-398: Glyph sidebar.left; tooltip, label and accessibility "Hide/Show Agents Sidebar", disabled with the menu via one shared helper LeoMenuCommands.sidebarToggle
Chose: Glyph sidebar.left; tooltip, label and accessibility "Hide/Show Agents Sidebar", disabled with the menu via one shared helper LeoMenuCommands.sidebarToggle
Why: P1
Commit: 5dc991b4d 7109883b5
Veto: [ ]

## D-806 · 2026-11-14 · B-398: Click goes through toggleLeoSidebar(_:), the same path as ⌘⇧L
Chose: Click goes through toggleLeoSidebar(_:), the same path as ⌘⇧L
Why: P1, P6
Commit: 5dc991b4d 7109883b5
Veto: [ ]

## D-807 · 2026-11-14 · B-398: Mac only
Chose: Mac only
Why: repo Mac/iOS rule
Commit: 5dc991b4d 7109883b5
Veto: [ ]

## D-808 · 2026-11-14 · B-398: Tooltip table entry "Show Sidebar" → "Show Agents Sidebar"
Chose: Tooltip table entry "Show Sidebar" → "Show Agents Sidebar"
Why: P1
Commit: 5dc991b4d 7109883b5
Veto: [ ]

## D-809 · 2026-11-15 · B-143: Keep the bounded wake (0.5 s, at most 10 s, stops once freed) for every closed terminal window
Chose: Keep the bounded wake (0.5 s, at most 10 s, stops once freed) for every closed terminal window
Why: P1, within P5
Commit: a4a73ce09 9c35501ff 77664703f abd906443 f84187b50 da8d504d4 a3fe1df0d 349a1f91e 1cae9a57b
Veto: [ ]

## D-810 · 2026-11-15 · B-143: Redo of New Tab whose parent window is gone opens a new window (newTab(from: nil) fallback)
Chose: Redo of New Tab whose parent window is gone opens a new window (newTab(from: nil) fallback)
Why: P1
Commit: a4a73ce09 9c35501ff 77664703f abd906443 f84187b50 da8d504d4 a3fe1df0d 349a1f91e 1cae9a57b
Veto: [ ]

## D-811 · 2026-11-15 · B-143: Windows AppKit holds past 10 s wait for the next event rather than a longer loop
Chose: Windows AppKit holds past 10 s wait for the next event rather than a longer loop
Why: P5 over P1 at the margin
Commit: a4a73ce09 9c35501ff 77664703f abd906443 f84187b50 da8d504d4 a3fe1df0d 349a1f91e 1cae9a57b
Veto: [ ]

## D-812 · 2026-11-15 · B-143: Release the agent toolbar's tracking separator when its window closes, so it stops holding the split view, controller and window
Chose: Release the agent toolbar's tracking separator when its window closes, so it stops holding the split view, controller and window
Why: P1
Commit: a4a73ce09 9c35501ff 77664703f abd906443 f84187b50 da8d504d4 a3fe1df0d 349a1f91e 1cae9a57b
Veto: [ ]

## D-813 · 2026-11-15 · B-402: Read "usage" as the context % and 5h % figures and kept both; only the context bar and cost were removed
Chose: Read "usage" as the context % and 5h % figures and kept both; only the context bar and cost were removed
Why: P2 Calm
Commit: 9f9382c00
Veto: [ ]

## D-814 · 2026-11-15 · B-402: Effort sits inside the model text node, so the header stays at most two nodes
Chose: Effort sits inside the model text node, so the header stays at most two nodes
Why: P2 Calm
Commit: 9f9382c00
Veto: [ ]

## D-815 · 2026-11-15 · Answer to B-401: when you relaunch all the finished agents in the…
Context: B-401 (when you relaunch all the finished agents in the sidebar revert back…) blocked question
Chose: accept your recommendation (yes (same pattern as D-788))
Why: the owner's answer
Commit: 339eb6d48 bf329b86f 039a03178 50805c6ce
Veto: n/a (owner)

## D-816 · 2026-11-15 · B-401: No client-side cache of `finished`; the agent JSON has no…
Chose: No client-side cache of `finished`; the agent JSON has no per-instance id that survives a restart
Why: P2, D-790
Commit: 339eb6d48 bf329b86f 039a03178 50805c6ce
Veto: [ ]

## D-817 · 2026-11-15 · B-401: Restore only at-rest states; `working` comes back as `unknown`
Chose: Restore only at-rest states; `working` comes back as `unknown`
Why: P2
Commit: 339eb6d48 bf329b86f 039a03178 50805c6ce
Veto: [ ]

## D-818 · 2026-11-15 · B-401: Persisted records keyed by name + attention token
Chose: Persisted records keyed by name + attention token
Why: P2
Commit: 339eb6d48 bf329b86f 039a03178 50805c6ce
Veto: [ ]

## D-819 · 2026-11-15 · B-401: Platform: both Mac and iOS, no app code, because the fix lives in the…
Chose: Platform: both Mac and iOS, no app code, because the fix lives in the daemon
Why: P3, D-789
Commit: 339eb6d48 bf329b86f 039a03178 50805c6ce
Veto: [ ]

## D-820 · 2026-11-15 · B-401: Extra Mac pin `daemonRestartBaselineWithUnknownClearsTheRow`, the Mac…
Chose: Extra Mac pin `daemonRestartBaselineWithUnknownClearsTheRow`, the Mac twin of the LeoKit P2 pin
Why: P2
Commit: 339eb6d48 bf329b86f 039a03178 50805c6ce
Veto: [ ]

## D-821 · 2026-11-15 · B-403: Rebuilt the stale shared xcframework inside the lane per verify.md
Chose: Rebuilt the stale shared xcframework inside the lane per verify.md (gitignored); moved macos/build aside to scratchpad instead of deleting it
Why: verify.md
Commit: b28f6ea2e
Veto: [ ]

## D-822 · 2026-11-16 · B-413: Needs you = displayed Needs You or Error state (including a failed-action error), or an…
Chose: Needs you = displayed Needs You or Error state (including a failed-action error), or an unread badge; working, finished, idle and stopped rows count only with unread
Why: P2
Commit: 57694ff39 21ec5304b
Veto: [ ]

## D-823 · 2026-11-16 · B-413: Collapsed groups, folded or offline machines, filtered-out rows and dispatch rows never…
Chose: Collapsed groups, folded or offline machines, filtered-out rows and dispatch rows never count
Why: Out (collapsed sections), P2
Commit: 57694ff39 21ec5304b
Veto: [ ]

## D-824 · 2026-11-16 · B-413: A row is in view when its midY is inside the unobscured area
Chose: A row is in view when its midY is inside the unobscured area
Why: AUTONOMY UX detail
Commit: 57694ff39 21ec5304b
Veto: [ ]

## D-825 · 2026-11-16 · B-413: Capsule at the top or bottom edge, material with a hairline, arrow plus "Needs you" or…
Chose: Capsule at the top or bottom edge, material with a hairline, arrow plus "Needs you" or "N need you", tinted by state (orange needs you, red error, accent unread)
Why: P1, P2
Commit: 57694ff39 21ec5304b
Veto: [ ]

## D-826 · 2026-11-16 · B-413: No fade: the capsule appears and disappears instantly (plan said fade; instant is…
Chose: No fade: the capsule appears and disappears instantly (plan said fade; instant is calmer and keeps hosted tests deterministic)
Why: P2
Commit: 57694ff39 21ec5304b
Veto: [ ]

## D-827 · 2026-11-16 · B-413: A click scrolls instantly, centering the nearest row; it never selects, attaches or…
Chose: A click scrolls instantly, centering the nearest row; it never selects, attaches or takes focus
Why: P6, P2
Commit: 57694ff39 21ec5304b
Veto: [ ]

## D-828 · 2026-11-16 · B-413: The capsule is an AppKit view acting as the single accessibility button; it takes focus…
Chose: The capsule is an AppKit view acting as the single accessibility button; it takes focus only from keyboard navigation with Full Keyboard Access on
Why: P1
Commit: 57694ff39 21ec5304b
Veto: [ ]

## D-829 · 2026-11-16 · B-413: VoiceOver label "Scroll up/down to <name>, <state>"; no new shortcut
Chose: VoiceOver label "Scroll up/down to <name>, <state>"; no new shortcut
Why: P1
Commit: 57694ff39 21ec5304b
Veto: [ ]

## D-830 · 2026-11-16 · B-413: Mac only; iOS has the needs-you inbox
Chose: Mac only; iOS has the needs-you inbox
Why: parity rule, Out
Commit: 57694ff39 21ec5304b
Veto: [ ]

## D-831 · 2026-11-16 · B-413: DEBUG-only `unread` fixture key: unnamed local agents read 0 when it's present; an…
Chose: DEBUG-only `unread` fixture key: unnamed local agents read 0 when it's present; an explicit 0 is honored
Why: verification tooling
Commit: 57694ff39 21ec5304b
Veto: [ ]

## D-832 · 2026-11-16 · B-404: Saved name is the suggested name with `/`, `\` and control characters turned into `_`,…
Chose: Saved name is the suggested name with `/`, `\` and control characters turned into `_`, leading dots stripped, capped at 200 bytes with the extension kept, `download` as fallback
Why: P3
Commit: 366b7c95a 13fe98425 cab873156 c71cdb762 56253d4e1 084a4b586 fb7765301 512cc89ce a11e8b850
Veto: [ ]

## D-833 · 2026-11-16 · B-404: Name clash gets "name 2.ext", "name 3.ext", up to 100, then a plain failure; never…
Chose: Name clash gets "name 2.ext", "name 3.ext", up to 100, then a plain failure; never overwrites
Why: P2
Commit: 366b7c95a 13fe98425 cab873156 c71cdb762 56253d4e1 084a4b586 fb7765301 512cc89ce a11e8b850
Veto: [ ]

## D-834 · 2026-11-16 · B-404: Fetch to a private local temp folder, then publish atomically into…
Chose: Fetch to a private local temp folder, then publish atomically into `<workspace>/downloads/` through the file backend; a failure or lost connection leaves nothing behind
Why: P3
Commit: 366b7c95a 13fe98425 cab873156 c71cdb762 56253d4e1 084a4b586 fb7765301 512cc89ce a11e8b850
Veto: [ ]

## D-835 · 2026-11-16 · B-404: `browser_downloads` is a new read-only tool listing kept downloads (absolute path and…
Chose: `browser_downloads` is a new read-only tool listing kept downloads (absolute path and `workspace_path`, newest first, 50 ended entries kept); works while the user drives
Why: D-759/D-762/D-764
Commit: 366b7c95a 13fe98425 cab873156 c71cdb762 56253d4e1 084a4b586 fb7765301 512cc89ce a11e8b850
Veto: [ ]

## D-836 · 2026-11-16 · B-404: A navigation that becomes a download returns navigate's normal ok
Chose: A navigation that becomes a download returns navigate's normal ok
Why: D-759
Commit: 366b7c95a 13fe98425 cab873156 c71cdb762 56253d4e1 084a4b586 fb7765301 512cc89ce a11e8b850
Veto: [ ]

## D-837 · 2026-11-16 · B-404: Pane strip: "Saved “x” to downloads/" hides after 5 s; failures say "Nothing was…
Chose: Pane strip: "Saved “x” to downloads/" hides after 5 s; failures say "Nothing was saved." and stay until dismissed; one VoiceOver announcement per outcome; close button at the trailing edge
Why: P2
Commit: 366b7c95a 13fe98425 cab873156 c71cdb762 56253d4e1 084a4b586 fb7765301 512cc89ce a11e8b850
Veto: [ ]

## D-838 · 2026-11-16 · B-404: Closing a tab cancels its downloads; triggers are attachment responses, types WebKit…
Chose: Closing a tab cancels its downloads; triggers are attachment responses, types WebKit can't show, `<a download>` to non-file URLs, and attachments inside frames
Why: P4
Commit: 366b7c95a 13fe98425 cab873156 c71cdb762 56253d4e1 084a4b586 fb7765301 512cc89ce a11e8b850
Veto: [ ]

## D-839 · 2026-11-16 · B-404: Download tests use a loopback HTTP server, because WebKit custom-scheme handlers never…
Chose: Download tests use a loopback HTTP server, because WebKit custom-scheme handlers never produce downloads
Why: test infrastructure
Commit: 366b7c95a 13fe98425 cab873156 c71cdb762 56253d4e1 084a4b586 fb7765301 512cc89ce a11e8b850
Veto: [ ]

## D-840 · 2026-11-16 · B-404: `removeStaging` added to the `LeoFileAccess` protocol, and `numbered` moved into LeoKit…
Chose: `removeStaging` added to the `LeoFileAccess` protocol, and `numbered` moved into LeoKit `LeoFileName`
Why: implementation approach
Commit: 366b7c95a 13fe98425 cab873156 c71cdb762 56253d4e1 084a4b586 fb7765301 512cc89ce a11e8b850
Veto: [ ]

## D-841 · 2026-11-16 · B-404: Logic and tool in LeoKit (both platforms); WKDownload glue and strip Mac only; iOS…
Chose: Logic and tool in LeoKit (both platforms); WKDownload glue and strip Mac only; iOS comes with B-305
Why: parity rule
Commit: 366b7c95a 13fe98425 cab873156 c71cdb762 56253d4e1 084a4b586 fb7765301 512cc89ce a11e8b850
Veto: [ ]

## D-842 · 2026-11-17 · B-407: Safari-style find bar above the page, count "2 of 12" / "No matches" / "1000+"
Chose: Safari-style find bar above the page, count "2 of 12" / "No matches" / "1000+"
Why: P1
Commit: c30891669 c8d1164aa bd5aac2b3 691561f32 408f62fe3 9a4c38661
Veto: [ ]

## D-843 · 2026-11-17 · B-407: ⌘F/⌘G/⌘⇧G claimed whenever focus is anywhere in the browser pane (page, URL field, find…
Chose: ⌘F/⌘G/⌘⇧G claimed whenever focus is anywhere in the browser pane (page, URL field, find field); terminal and editor paths untouched
Why: P1
Commit: c30891669 c8d1164aa bd5aac2b3 691561f32 408f62fe3 9a4c38661
Veto: [ ]

## D-844 · 2026-11-17 · B-407: Finding is reading: no user-input event, no agent takeover
Chose: Finding is reading: no user-input event, no agent takeover
Why: P2
Commit: c30891669 c8d1164aa bd5aac2b3 691561f32 408f62fe3 9a4c38661
Veto: [ ]

## D-845 · 2026-11-17 · B-407: Esc in the find field closes the bar, clears highlights, returns focus to the page
Chose: Esc in the find field closes the bar, clears highlights, returns focus to the page
Why: P1
Commit: c30891669 c8d1164aa bd5aac2b3 691561f32 408f62fe3 9a4c38661
Veto: [ ]

## D-846 · 2026-11-17 · B-407: Bar stays open across tab switches and page loads and re-searches; ⌘G with no query…
Chose: Bar stays open across tab switches and page loads and re-searches; ⌘G with no query opens the bar
Why: P2
Commit: c30891669 c8d1164aa bd5aac2b3 691561f32 408f62fe3 9a4c38661
Veto: [ ]

## D-847 · 2026-11-17 · B-407: Case-insensitive, no options; Edit ▸ Find shows no key equivalents, same as terminal…
Chose: Case-insensitive, no options; Edit ▸ Find shows no key equivalents, same as terminal and editor
Why: P1 / item Out
Commit: c30891669 c8d1164aa bd5aac2b3 691561f32 408f62fe3 9a4c38661
Veto: [ ]

## D-848 · 2026-11-17 · B-407: Query is kept after Esc (result and highlights cleared); reopening searches it again
Chose: Query is kept after Esc (result and highlights cleared); reopening searches it again
Why: P2
Commit: c30891669 c8d1164aa bd5aac2b3 691561f32 408f62fe3 9a4c38661
Veto: [ ]

## D-849 · 2026-11-17 · B-407: Reveal scrolls the page only, not inner overflow:auto containers
Chose: Reveal scrolls the page only, not inner overflow:auto containers
Why: scope (accepted gap)
Commit: c30891669 c8d1164aa bd5aac2b3 691561f32 408f62fe3 9a4c38661
Veto: [ ]

## D-850 · 2026-11-17 · B-407: Whitespace and nbsp collapse to one space, <br> counts as a break
Chose: Whitespace and nbsp collapse to one space, <br> counts as a break
Why: P1
Commit: c30891669 c8d1164aa bd5aac2b3 691561f32 408f62fe3 9a4c38661
Veto: [ ]

## D-851 · 2026-11-17 · B-405: browser_upload is a new tool and fails with user_has_control while the user drives
Chose: browser_upload is a new tool and fails with user_has_control while the user drives
Why: D-732/D-734/D-764
Commit: 7c59a30c0 f71a7cab5 f2f359424 cbd7623e4 340397e04 c17d54bed 76a1d3962
Veto: [ ]

## D-852 · 2026-11-17 · B-405: Upload paths are workspace-relative or absolute inside the workspace; outside is…
Chose: Upload paths are workspace-relative or absolute inside the workspace; outside is invalid_args
Why: P3, P4
Commit: 7c59a30c0 f71a7cab5 f2f359424 cbd7623e4 340397e04 c17d54bed 76a1d3962
Veto: [ ]

## D-853 · 2026-11-17 · B-405: Upload limits 20 files / 25 MB / 120 s; missing path is no_such_file; folder is…
Chose: Upload limits 20 files / 25 MB / 120 s; missing path is no_such_file; folder is invalid_args
Why: P2
Commit: 7c59a30c0 f71a7cab5 f2f359424 cbd7623e4 340397e04 c17d54bed 76a1d3962
Veto: [ ]

## D-854 · 2026-11-17 · B-405: browser_upload result shape {name,size,workspace_path} with no absolute path, matching…
Chose: browser_upload result shape {name,size,workspace_path} with no absolute path, matching browser_downloads
Why: D-835
Commit: 7c59a30c0 f71a7cab5 f2f359424 cbd7623e4 340397e04 c17d54bed 76a1d3962
Veto: [ ]

## D-855 · 2026-11-17 · B-405: Snapshot marks file inputs [file] [multiple] [accept] [disabled] [hidden], including…
Chose: Snapshot marks file inputs [file] [multiple] [accept] [disabled] [hidden], including hidden inputs
Why: Done #3
Commit: 7c59a30c0 f71a7cab5 f2f359424 cbd7623e4 340397e04 c17d54bed 76a1d3962
Veto: [ ]

## D-856 · 2026-11-17 · B-405: Picker is a standalone "Choose from Workspace" panel rooted at the workspace; "Choose…
Chose: Picker is a standalone "Choose from Workspace" panel rooted at the workspace; "Choose from Mac…" is secondary; folder inputs and agents with no workspace go straight to Finder
Why: P1, P2
Commit: 7c59a30c0 f71a7cab5 f2f359424 cbd7623e4 340397e04 c17d54bed 76a1d3962
Veto: [ ]

## D-857 · 2026-11-17 · B-405: Chosen files are copied to a per-app temp folder, removed on browser close and swept at…
Chose: Chosen files are copied to a per-app temp folder, removed on browser close and swept at launch, the same for local and SFTP
Why: P3, D-834
Commit: 7c59a30c0 f71a7cab5 f2f359424 cbd7623e4 340397e04 c17d54bed 76a1d3962
Veto: [ ]

## D-858 · 2026-11-17 · B-405: Added a file_error code for permission errors and lost connections; an agent with no…
Chose: Added a file_error code for permission errors and lost connections; an agent with no workspace gets no_such_file with a clear message
Why: P2
Commit: 7c59a30c0 f71a7cab5 f2f359424 cbd7623e4 340397e04 c17d54bed 76a1d3962
Veto: [ ]

## D-859 · 2026-11-17 · B-405: Upload tool and reader in LeoKit; picker Mac only, iOS picker with B-305
Chose: Upload tool and reader in LeoKit; picker Mac only, iOS picker with B-305
Why: D-841
Commit: 7c59a30c0 f71a7cab5 f2f359424 cbd7623e4 340397e04 c17d54bed 76a1d3962
Veto: [ ]

## D-860 · 2026-11-17 · B-408: ⌘[ / ⌘] / ⌘⇧T claimed only while focus is in the browser pane; Ghostty undo/goto_split…
Chose: ⌘[ / ⌘] / ⌘⇧T claimed only while focus is in the browser pane; Ghostty undo/goto_split untouched elsewhere
Why: P1, follows D-843
Commit: 4eb1b7a61 e583db40a d1d21bef9 5ad646332
Veto: [ ]

## D-861 · 2026-11-17 · B-408: History menu (Back, Forward, Reopen Closed Tab) between View and Agents, no key…
Chose: History menu (Back, Forward, Reopen Closed Tab) between View and Agents, no key equivalents
Why: P1, D-847
Commit: 4eb1b7a61 e583db40a d1d21bef9 5ad646332
Veto: [ ]

## D-862 · 2026-11-17 · B-408: Every close is reopenable (user ×, agent tool, window.close()); blank tabs skipped; cap…
Chose: Every close is reopenable (user ×, agent tool, window.close()); blank tabs skipped; cap 20 per agent; stack dies with the browser
Why: P2
Commit: 4eb1b7a61 e583db40a d1d21bef9 5ad646332
Veto: [ ]

## D-863 · 2026-11-17 · B-408: Reopened tab returns at its old index with its UA override; back history not restored
Chose: Reopened tab returns at its old index with its UA override; back history not restored
Why: P1
Commit: 4eb1b7a61 e583db40a d1d21bef9 5ad646332
Veto: [ ]

## D-864 · 2026-11-17 · B-408: Reopen and history jumps count as user input and take control; impossible actions beep
Chose: Reopen and history jumps count as user input and take control; impossible actions beep
Why: P2
Commit: 4eb1b7a61 e583db40a d1d21bef9 5ad646332
Veto: [ ]

## D-865 · 2026-11-17 · B-408: Press-and-hold 0.4 s, history menus show 20 entries, titles cut at 60 chars, VoiceOver…
Chose: Press-and-hold 0.4 s, history menus show 20 entries, titles cut at 60 chars, VoiceOver show-menu
Why: P1
Commit: 4eb1b7a61 e583db40a d1d21bef9 5ad646332
Veto: [ ]

## D-866 · 2026-11-17 · B-408: Focus moves to the replacement page when the focused page leaves the slot
Chose: Focus moves to the replacement page when the focused page leaves the slot
Why: P1
Commit: 4eb1b7a61 e583db40a d1d21bef9 5ad646332
Veto: [ ]

## D-867 · 2026-11-17 · B-408: A reopen whose URL-mapping load fails is logged and the entry is lost
Chose: A reopen whose URL-mapping load fails is logged and the entry is lost
Why: P2, accepted
Commit: 4eb1b7a61 e583db40a d1d21bef9 5ad646332
Veto: [ ]

## D-868 · 2026-11-17 · B-408: A stale focus claim can linger if a slot isn't the winning viewer when its page is…
Chose: A stale focus claim can linger if a slot isn't the winning viewer when its page is released
Why: accepted edge
Commit: 4eb1b7a61 e583db40a d1d21bef9 5ad646332
Veto: [ ]

## D-869 · 2026-11-17 · B-406: New `browser_pdf` tool, plus `path` on `browser_screenshot` (`full_page` already existed)
Chose: New `browser_pdf` tool, plus `path` on `browser_screenshot` (`full_page` already existed)
Why: item, D-759
Commit: 4700533e3 5811a2892 1b238241d ddffab505 2a0a0914b 6f356bbd8 c8405bd39
Veto: [ ]

## D-870 · 2026-11-17 · B-406: Saved PDF is one continuous page of the whole document, not paginated for printing…
Chose: Saved PDF is one continuous page of the whole document, not paginated for printing (WebKit splits past 14,400 pt)
Why: P1, item Out
Commit: 4700533e3 5811a2892 1b238241d ddffab505 2a0a0914b 6f356bbd8 c8405bd39
Veto: [ ]

## D-871 · 2026-11-17 · B-406: Default capture target `downloads/<title>.pdf|.png`, falling back to host name, then…
Chose: Default capture target `downloads/<title>.pdf|.png`, falling back to host name, then `page`
Why: D-832, D-834, P3
Commit: 4700533e3 5811a2892 1b238241d ddffab505 2a0a0914b 6f356bbd8 c8405bd39
Veto: [ ]

## D-872 · 2026-11-17 · B-406: A capture name clash gets a numbered name and the real name is reported; nothing is…
Chose: A capture name clash gets a numbered name and the real name is reported; nothing is overwritten
Why: D-833, P2
Commit: 4700533e3 5811a2892 1b238241d ddffab505 2a0a0914b 6f356bbd8 c8405bd39
Veto: [ ]

## D-873 · 2026-11-17 · B-406: Capture path rules: workspace-relative or absolute inside the workspace; trailing `/`…
Chose: Capture path rules: workspace-relative or absolute inside the workspace; trailing `/` means default name; missing folders created; missing extension appended; wrong extension, `..` or outside path is `invalid_args`
Why: P3
Commit: 4700533e3 5811a2892 1b238241d ddffab505 2a0a0914b 6f356bbd8 c8405bd39
Veto: [ ]

## D-874 · 2026-11-17 · B-406: A screenshot with `path` returns the saved path, not the image
Chose: A screenshot with `path` returns the saved path, not the image
Why: P2
Commit: 4700533e3 5811a2892 1b238241d ddffab505 2a0a0914b 6f356bbd8 c8405bd39
Veto: [ ]

## D-875 · 2026-11-17 · B-406: Captures are reads: they work while the user drives
Chose: Captures are reads: they work while the user drives
Why: D-844, D-835
Commit: 4700533e3 5811a2892 1b238241d ddffab505 2a0a0914b 6f356bbd8 c8405bd39
Veto: [ ]

## D-876 · 2026-11-17 · B-406: Save Page as PDF… ⇧⌘S, Save Full-Page Screenshot… ⌥⇧⌘S; enabled only with focus in the…
Chose: Save Page as PDF… ⇧⌘S, Save Full-Page Screenshot… ⌥⇧⌘S; enabled only with focus in the browser pane and a page loaded
Why: P1, D-843
Commit: 4700533e3 5811a2892 1b238241d ddffab505 2a0a0914b 6f356bbd8 c8405bd39
Veto: [ ]

## D-877 · 2026-11-17 · B-406: Save uses a one-field workspace path sheet, because NSSavePanel can't browse SFTP
Chose: Save uses a one-field workspace path sheet, because NSSavePanel can't browse SFTP
Why: P3
Commit: 4700533e3 5811a2892 1b238241d ddffab505 2a0a0914b 6f356bbd8 c8405bd39
Veto: [ ]

## D-878 · 2026-11-17 · B-406: Saved strip shown for menu saves only, with D-837 copy
Chose: Saved strip shown for menu saves only, with D-837 copy
Why: P2
Commit: 4700533e3 5811a2892 1b238241d ddffab505 2a0a0914b 6f356bbd8 c8405bd39
Veto: [ ]

## D-879 · 2026-11-17 · B-406: Capture tool and logic in LeoKit (both platforms); menu/sheet/WebKit Mac only, iOS with…
Chose: Capture tool and logic in LeoKit (both platforms); menu/sheet/WebKit Mac only, iOS with B-305
Why: D-841
Commit: 4700533e3 5811a2892 1b238241d ddffab505 2a0a0914b 6f356bbd8 c8405bd39
Veto: [ ]

## D-880 · 2026-11-17 · B-406: Capture path details: empty path is invalid_args; a real extension is 1–8 ASCII…
Chose: Capture path details: empty path is invalid_args; a real extension is 1–8 ASCII letters/digits; default name never doubles an extension; `/ws/` saves the default name at the workspace root, `/ws` is rejected; save errors become `save_failed`; menu items disabled on about:blank and while the sheet is up
Why: implementer
Commit: 4700533e3 5811a2892 1b238241d ddffab505 2a0a0914b 6f356bbd8 c8405bd39
Veto: [ ]

## D-881 · 2026-11-17 · B-406: Full-page PNG is rendered from createPDF over a rect capped at viewport width ×…
Chose: Full-page PNG is rendered from createPDF over a rect capped at viewport width × min(scrollHeight, 16,384 pt), replacing takeSnapshot (blank below the viewport)
Why: bug fix
Commit: 4700533e3 5811a2892 1b238241d ddffab505 2a0a0914b 6f356bbd8 c8405bd39
Veto: [ ]


## D-882 · 2026-11-17 · B-409: Shortcuts for browser actions
Chose: ⌥⌘O Open in Default Browser, ⇧⌘C Copy URL, ⇧⌘⌫ Clear Site Data…, claimed only with focus in the browser pane
Why: P1 — matches the D-843/D-860 pane-focus pattern so terminal shortcuts are untouched
Commit: af07a367d 59dc7311a c1b389c48 e3b9744fb a4af0d86c eda4cb7ae
Veto: [ ]

## D-883 · 2026-11-17 · B-409: Where the actions live
Chose: Browser menu after History (Open, Copy URL, separator, Clear Site Data for This Agent…), mirrored in the pane's More menu which works without pane focus
Why: P1 — discoverable from the menu bar and the pane
Commit: af07a367d 59dc7311a c1b389c48 e3b9744fb a4af0d86c eda4cb7ae
Veto: [ ]

## D-884 · 2026-11-17 · B-409: Remote localhost in the default browser
Chose: Opens through the forwarded 127.0.0.1:<port>; if the machine isn't reachable a sheet explains and nothing opens; only http(s) URLs with a host are sent, checked before and after port mapping
Why: P3 — the Mac's browser can't reach the remote's localhost directly
Commit: af07a367d 59dc7311a c1b389c48 e3b9744fb a4af0d86c eda4cb7ae
Veto: [ ]

## D-885 · 2026-11-17 · B-409: Remote port stability
Chose: Each page keeps its remote port across a reconnect
Why: P3 — fix round: reconnects must not silently re-point pages
Commit: af07a367d 59dc7311a c1b389c48 e3b9744fb a4af0d86c eda4cb7ae
Veto: [ ]

## D-886 · 2026-11-17 · B-409: Copy URL contents
Chose: Copies the address in the agent's terms, as text and as a URL; disabled for no page or blank
Why: P3 — the agent's view of the URL is what users paste back to it
Commit: af07a367d 59dc7311a c1b389c48 e3b9744fb a4af0d86c eda4cb7ae
Veto: [ ]

## D-887 · 2026-11-17 · B-409: Clear Site Data scope
Chose: Removes every WebKit data type from that agent's own store only, without a reload; downloads, history, closed tabs and UA overrides stay; alert names the agent and machine
Why: P1/P2 — per-agent isolation; never touch other agents' state
Commit: af07a367d 59dc7311a c1b389c48 e3b9744fb a4af0d86c eda4cb7ae
Veto: [ ]

## D-888 · 2026-11-17 · B-409: Clear confirmation keys
Chose: Cancel plus a destructive Clear Site Data button; Return picks neither, Escape cancels
Why: P1 — a destructive action must never fire on a stray Return
Commit: af07a367d 59dc7311a c1b389c48 e3b9744fb a4af0d86c eda4cb7ae
Veto: [ ]

## D-889 · 2026-11-17 · B-409: Platform
Chose: Mac only
Why: Parity rule — the iOS app has no agent browser pane yet
Commit: af07a367d 59dc7311a c1b389c48 e3b9744fb a4af0d86c eda4cb7ae
Veto: [ ]


## D-890 · 2026-11-17 · B-410: Permission prompt surface
Chose: An in-pane bar under the handoff banner, not a sheet or WebKit's own prompt
Why: P1, P2 — an agent-triggered request must not freeze the window it shares with terminals
Commit: 931400cc2 47a9d3dab 27af451fa cf33195e8 5f68ac1c0
Veto: [ ]

## D-891 · 2026-11-17 · B-410: Permission prompt copy and keys
Chose: '<agent> · <site> wants to use your camera | microphone | camera and microphone | location', detail 'Only you can answer. Your answer lasts until this tab closes.'; Don't Allow / Allow with no key equivalents
Why: P1, P3 — Return never grants
Commit: 931400cc2 47a9d3dab 27af451fa cf33195e8 5f68ac1c0
Veto: [ ]

## D-892 · 2026-11-17 · B-410: Deny when not visible
Chose: Requests are denied without asking unless the tab is active in an on-screen, unminimised, unoccluded window
Why: AC — deny is the default when the pane isn't visible
Commit: 931400cc2 47a9d3dab 27af451fa cf33195e8 5f68ac1c0
Veto: [ ]

## D-893 · 2026-11-17 · B-410: Answer scope
Chose: Remembered per tab, per site (scheme, host, port) and per kind; auto-denies and withdrawn asks not remembered; camera+mic counts as allowed only when both are
Why: AC, P2
Commit: 931400cc2 47a9d3dab 27af451fa cf33195e8 5f68ac1c0
Veto: [ ]

## D-894 · 2026-11-17 · B-410: Withdrawing pending asks
Chose: A pending ask is denied and withdrawn on tab switch, pane hide, close, navigation or content-process death; covering or minimising an already-shown ask does not withdraw it
Why: P2 — never leave a page hanging on a prompt nobody can see
Commit: 931400cc2 47a9d3dab 27af451fa cf33195e8 5f68ac1c0
Veto: [ ]

## D-895 · 2026-11-17 · B-410: Agents and prompts
Chose: No tool can answer; browser_tabs gains waiting_on_user {permission, site}, snapshots open with a waiting line, each deny writes a permission_denied console line; answering doesn't take control
Why: D-759/D-764, D-844, P2 — pages ask the human, never an agent
Commit: 931400cc2 47a9d3dab 27af451fa cf33195e8 5f68ac1c0
Veto: [ ]

## D-896 · 2026-11-17 · B-410: No new attention state
Chose: No new sidebar state or notification for a waiting prompt
Why: P2 — never invent states
Commit: 931400cc2 47a9d3dab 27af451fa cf33195e8 5f68ac1c0
Veto: [ ]

## D-897 · 2026-11-17 · B-410: Geolocation delegate
Chose: Declared by ObjC selector (public macOS 27 selector plus WebKit's private twin for macOS 26 and earlier) because the build SDK lacks it
Why: P1 — works across supported macOS versions
Commit: 931400cc2 47a9d3dab 27af451fa cf33195e8 5f68ac1c0
Veto: [ ]

## D-898 · 2026-11-17 · B-410: Usage strings
Chose: Camera/microphone/location usage strings reworded to Leo copy; entitlements unchanged
Why: Item note
Commit: 931400cc2 47a9d3dab 27af451fa cf33195e8 5f68ac1c0
Veto: [ ]

## D-899 · 2026-11-17 · B-410: Hidden-tab grant reuse (accepted risk)
Chose: WebKit may reuse a grant a human already allowed for that tab, site and kind while the tab is hidden; no capture mute on hide
Why: AC — the answer lasts for the tab's session; muting would break background calls and geolocation has no public API. Veto if you'd rather mute capture on hide
Commit: 931400cc2 47a9d3dab 27af451fa cf33195e8 5f68ac1c0
Veto: [ ]

## D-900 · 2026-11-17 · B-410: Platform
Chose: Mac only; ledger and agent state in LeoKit
Why: Item Out; D-841
Commit: 931400cc2 47a9d3dab 27af451fa cf33195e8 5f68ac1c0
Veto: [ ]


## D-901 · 2026-11-17 · B-411: New interaction tools
Chose: browser_hover (ref), browser_select_option (ref, values), browser_drag (start_ref, end_ref), addressed by snapshot ref like browser_click, B-307 wording
Why: D-759 — new tools, not overloads
Commit: f0f3e75cc 488f0e8e3 5e81f50a2
Veto: [ ]

## D-902 · 2026-11-17 · B-411: Gating and errors
Chose: All three gated by changesPage (user_has_control while the user drives); stale refs return stale_ref
Why: D-762, D-860..D-868, P2
Commit: f0f3e75cc 488f0e8e3 5e81f50a2
Veto: [ ]

## D-903 · 2026-11-17 · B-411: Hover mechanism
Chose: Native leftMouseDragged with no mouse-down
Why: WebKit drops plain mouseMoved for a non-key window, and parked tabs are never key
Commit: f0f3e75cc 488f0e8e3 5e81f50a2
Veto: [ ]

## D-904 · 2026-11-17 · B-411: Select semantics
Chose: JS-only; match value then label; fire input then change; return {value,label} pairs; 1..100 values, no deselect-all
Why: Matches Playwright's selectOption closely without native input
Commit: f0f3e75cc 488f0e8e3 5e81f50a2
Veto: [ ]

## D-905 · 2026-11-17 · B-411: Drag mechanism
Chose: Script DragEvents with a shared DataTransfer for HTML5-draggable sources; otherwise a native press, 8 moves and a release, released even on cancel or failure
Why: No cursor-bound native drag session; never leave a button stuck down
Commit: f0f3e75cc 488f0e8e3 5e81f50a2
Veto: [ ]

## D-906 · 2026-11-17 · B-411: Drag result and pointer-drag gap (accepted)
Chose: drag returns ok even if the target refuses the drop; native drag moves report buttons == 0, so some pointer-drag libraries won't drag (documented in the description)
Why: Playwright doesn't report drop acceptance either; patching MouseEvent.prototype was rejected
Commit: f0f3e75cc 488f0e8e3 5e81f50a2
Veto: [ ]

## D-907 · 2026-11-17 · B-411: Platform
Chose: Schemas, scripts, parsing and executor in LeoKit; native events Mac only; iOS wiring deferred to B-305
Why: Parity rule — logic shared, platform glue per app
Commit: f0f3e75cc 488f0e8e3 5e81f50a2
Veto: [ ]


## D-908 · 2026-11-17 · B-412: Dialog surface
Chose: In-pane bar under the permission bar; no sheet, no new sidebar state
Why: D-890, P2
Commit: e25ba26c4 adbf40534 43b11c316 f726d8f8f a1b40c2f2 370570572
Veto: [ ]

## D-909 · 2026-11-17 · B-412: Dialog keys and buttons
Chose: Bar buttons have no key equivalents; Return in a prompt field means OK, Escape Cancel; alert OK only, confirm/prompt Cancel and OK, beforeunload Stay on Page / Leave Page
Why: P1 — Return never silently accepts a destructive confirm
Commit: e25ba26c4 adbf40534 43b11c316 f726d8f8f a1b40c2f2 370570572
Veto: [ ]

## D-910 · 2026-11-17 · B-412: browser_dialog tool shape
Chose: browser_dialog {action: accept|dismiss, text?, tab?}, follows user_has_control; text only with accept on a prompt (else invalid_args); returns ok
Why: D-759, D-762
Commit: e25ba26c4 adbf40534 43b11c316 f726d8f8f a1b40c2f2 370570572
Veto: [ ]

## D-911 · 2026-11-17 · B-412: Dialog-aware tool flow
Chose: browser_dialog skips the serial gate; any other call that triggers a dialog returns at once with it; while pending only tabs/downloads/console/tab_new/select/close/wait/dialog are allowed (screenshot, user_agent, hover/select/drag, click/type fail with dialog_open)
Why: A stuck call can't block the answer
Commit: e25ba26c4 adbf40534 43b11c316 f726d8f8f a1b40c2f2 370570572
Veto: [ ]

## D-912 · 2026-11-17 · B-412: What the agent learns
Chose: dialog_open on page tools, the pending dialog in browser_tabs, a one-time dialog_handled note when the user answered first; never what the user typed; page text capped at 1,000 chars and JSON-quoted
Why: P2; untrusted page text stays data
Commit: e25ba26c4 adbf40534 43b11c316 f726d8f8f a1b40c2f2 370570572
Veto: [ ]

## D-913 · 2026-11-17 · B-412: Pending dialog lifetime
Chose: No auto-answer; a hidden tab's dialog stays pending; withdrawn on tab close, teardown, process death or committed navigation; a second dialog in the same tab is dismissed at once
Why: Whoever answers first wins; never answer for the human
Commit: e25ba26c4 adbf40534 43b11c316 f726d8f8f a1b40c2f2 370570572
Veto: [ ]

## D-914 · 2026-11-17 · B-412: Agent answers only seen dialogs
Chose: An agent's answer applies only to a dialog it was shown; an unseen one is reported via dialog_open and left pending
Why: Fix round 1 — concurrency review
Commit: e25ba26c4 adbf40534 43b11c316 f726d8f8f a1b40c2f2 370570572
Veto: [ ]

## D-915 · 2026-11-17 · B-412: beforeunload
Chose: Covered via WebKit's private selector; both sides see the generic 'Leave this page?' text
Why: AC — beforeunload dialogs are covered
Commit: e25ba26c4 adbf40534 43b11c316 f726d8f8f a1b40c2f2 370570572
Veto: [ ]

## D-916 · 2026-11-17 · B-412: Platform
Chose: Desk, tool and executor in LeoKit; WebKit glue and bar Mac only; iOS UI deferred to B-305
Why: D-879, D-900; parity rule
Commit: e25ba26c4 adbf40534 43b11c316 f726d8f8f a1b40c2f2 370570572
Veto: [ ]

## D-917 · 2026-11-17 · B-305: Second browser provider over HTTPS/SSE
Chose: iOS is a second browser provider over HTTPS/SSE (daemon already accepts device tokens, no leo change); it claims unowned requests after a 1.5 s grace so a connected Mac wins, and claims requests it owns at once
Why: P1, P2
Commit: 777769817 62bf31eff f2abff2eb 917ba36b8 74ed88f3e c93ac9b3d 3f932ab48 e121cb20f 57aaa0632
Veto: [ ]

## D-918 · 2026-11-17 · B-305: Remote localhost explanation, no route
Chose: Remote localhost gets no route, only a plain `localhost_unreachable` explanation in the tool error and the pane; Open in Safari is disabled for those URLs; a daemon proxy is a backlog follow-up
Why: P3, P2
Commit: 777769817 62bf31eff f2abff2eb 917ba36b8 74ed88f3e c93ac9b3d 3f932ab48 e121cb20f 57aaa0632
Veto: [ ]

## D-919 · 2026-11-17 · B-305: File tools unsupported on iOS
Chose: Upload, pdf, screenshot `path` and download saving return `unsupported` on iOS (no file backend); the tool list stays identical to the Mac's
Why: scope-cut allowance, D-841/D-859/D-879
Commit: 777769817 62bf31eff f2abff2eb 917ba36b8 74ed88f3e c93ac9b3d 3f932ab48 e121cb20f 57aaa0632
Veto: [ ]

## D-920 · 2026-11-17 · B-305: Agent input as page JS events
Chose: Agent input on iOS uses page JS events; only trusted taps/keys take control
Why: P4, D-844/D-864
Commit: 777769817 62bf31eff f2abff2eb 917ba36b8 74ed88f3e c93ac9b3d 3f932ab48 e121cb20f 57aaa0632
Veto: [ ]

## D-921 · 2026-11-17 · B-305: Backgrounding behavior
Chose: On background: in-flight calls answered `cancelled`, permission asks denied and withdrawn, dialogs stay pending, then the stream closes; resume re-registers and recovers
Why: P2, D-894/D-913
Commit: 777769817 62bf31eff f2abff2eb 917ba36b8 74ed88f3e c93ac9b3d 3f932ab48 e121cb20f 57aaa0632
Veto: [ ]

## D-922 · 2026-11-17 · B-305: iOS system find bar, picker and prompts
Chose: System find bar and WebKit file picker replace D-842/D-856 on iOS; geolocation denied; camera/mic reuse the D-890–D-895 copy; Clear Site Data uses a destructive alert
Why: P1/HIG
Commit: 777769817 62bf31eff f2abff2eb 917ba36b8 74ed88f3e c93ac9b3d 3f932ab48 e121cb20f 57aaa0632
Veto: [ ]

## D-923 · 2026-11-17 · B-305: Agent Browser on This iPhone setting
Chose: 
Why: "Agent Browser on This iPhone" setting defaults on, mirroring the Mac; Mac copy reused for the pane
Commit: 777769817 62bf31eff f2abff2eb 917ba36b8 74ed88f3e c93ac9b3d 3f932ab48 e121cb20f 57aaa0632
Veto: [ ]

## D-924 · 2026-11-17 · B-305: Platform
Chose: 
Why: Platform call: both. Session, registry and loopback policy moved to LeoKit; the Mac only switched to the moved types
Commit: 777769817 62bf31eff f2abff2eb 917ba36b8 74ed88f3e c93ac9b3d 3f932ab48 e121cb20f 57aaa0632
Veto: [ ]

## D-925 · 2026-11-17 · B-419: Platform
Chose: Mac only: AppKit pane UI, iOS has no pane equivalent, so nothing goes in LeoKit
Why: P1
Commit: 521c151a4 e63df929f
Veto: [ ]

## D-926 · 2026-11-17 · B-419: Escape restores the page address
Chose: Escape restores the page address and resumes following
Why: P1 Safari parity
Commit: 521c151a4 e63df929f
Veto: [ ]

## D-927 · 2026-11-17 · B-419: Blur drops an unsent edit
Chose: Leaving the bar with an unsent edit drops the edit and shows the page URL
Why: P1
Commit: 521c151a4 e63df929f
Veto: [ ]

## D-928 · 2026-11-17 · B-419: Commit and tab change hand back
Chose: Return commit and a tab change hand the bar back to the page
Why: P1
Commit: 521c151a4 e63df929f
Veto: [ ]

## D-929 · 2026-11-17 · B-420: Platform
Chose: Mac only: AppKit pane UI; B-305 already did the iOS tap-select
Why: P1 keyboard-first, Safari parity
Commit: c587cb529
Veto: [ ]

## D-930 · 2026-11-17 · B-420: ⌘L while focused re-selects
Chose: ⌘L while the field is already focused re-selects everything, as Safari does
Why: P1
Commit: c587cb529
Veto: [ ]

## D-931 · 2026-11-17 · B-420: ⌘L scope
Chose: ⌘L claimed only with focus in the browser pane; elsewhere the Browser ▸ Open Location item is disabled
Why: P1/P2
Commit: c587cb529
Veto: [ ]

## D-932 · 2026-11-17 · B-421: Stopped agent keeps its browser
Chose: A stopped agent's open browser pane and browser stay live; a restart reuses the browser; the pane doesn't yet show "stopped"
Why: P2
Commit: 8979b86f9 1aa02dc52 3ea196aac
Veto: [ ]

## D-933 · 2026-11-17 · B-421: Stop-cancel message
Chose: Calls cancelled by a stop get their own message, "The agent stopped"; the close path keeps "The agent's browser was closed"
Why: P2
Commit: 8979b86f9 1aa02dc52 3ea196aac
Veto: [ ]

## D-934 · 2026-11-17 · B-422: Platform
Chose: iOS only; the crash is in the hosted iOS LeoTests and no LeoKit code is involved
Why: AUTONOMY (bug/flake fixes; state the platform call)
Commit: 79271cf06 db3b550f2
Veto: [ ]

## D-935 · 2026-11-17 · B-422: Test-host-only gate
Chose: Gate launch sends only under the XCTest host (LaunchPolicy.send, XCTestConfigurationFilePath set); PushCleanupClient, PushNotifications and AppFeature untouched, product behavior unchanged
Why: AUTONOMY (a test-only fix is fine; don't change product behavior to hide a test crash)
Commit: 79271cf06 db3b550f2
Veto: [ ]

## D-936 · 2026-11-17 · B-422: Gate every lifecycle send
Chose: Gate .task and both scene-phase sends instead of stubbing each dependency; the host also reached PairedDaemonsClient.load and PushClient calls
Why: closes all routes to unimplemented test values
Commit: 79271cf06 db3b550f2
Veto: [ ]

## D-937 · 2026-11-17 · B-426: Platform
Chose: Mac only: AppKit pane UI, nothing in LeoKit
Why: D-925 / AUTONOMY
Commit: 4e0c561ea a0cb2acc6 792fb4298
Veto: [ ]

## D-938 · 2026-11-17 · B-426: Typed address during load
Chose: After Return the bar shows the typed address while the page loads, then follows the page again; only a load that starts after the send ends it
Why: P1 Safari parity, D-928
Commit: 4e0c561ea a0cb2acc6 792fb4298
Veto: [ ]

## D-939 · 2026-11-17 · B-426: Failed load falls back
Chose: A failed or cancelled load, or a navigation that can't start, drops the typed address and shows the page URL
Why: P2, D-928
Commit: 4e0c561ea a0cb2acc6 792fb4298
Veto: [ ]

## D-940 · 2026-11-17 · Answer to B-311:…
Context: B-311 (LeoTerminalControlCTests.controlCInterruptsAShownTerminalRowsProcess…) blocked question
Chose: retry — land the fix from 893d72b3b, re-enable the test, and verify it on hosted CI (not Dionysus's key-window skip).
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-941 · 2026-11-17 · Answer to B-321: ios/LeoFeatures/Package.resolved on main is stale;…
Context: B-321 (ios/LeoFeatures/Package.resolved on main is stale; swift test…) blocked question
Chose: close
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-942 · 2026-11-17 · Answer to B-324: Move, copy, and duplicate agents from the Mac and iOS…
Context: B-324 (Move, copy, and duplicate agents from the Mac and iOS apps) blocked question
Chose: done — the agent move UI shipped in leo-v0.28.0 and the bundled leo 0.84.1 has the move route; verify a live move once and mark it done.
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-943 · 2026-11-17 · Answer to B-317: Key-window tests all skip on Dionysus while system…
Context: B-317 (Key-window tests all skip on Dionysus while system prompts hold the foreground) blocked question
Chose: close
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-944 · 2026-11-17 · Answer to B-338: iOS UI test…
Context: B-338 (iOS UI test…) blocked question
Chose: close
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-945 · 2026-11-17 · Answer to B-344: Sometimes when I switch to an agent with the chat…
Context: B-344 (Sometimes when I switch to an agent with the chat open, the chat…) blocked question
Chose: close
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-946 · 2026-11-17 · Answer to B-367: Sometimes when you message the agent in the chat, it…
Context: B-367 (Sometimes when you message the agent in the chat, it doesn't respond…) blocked question
Chose: close
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-947 · 2026-11-17 · Answer to B-373: the update button on macos overflows now. not good.…
Context: B-373 (the update button on macos overflows now. not good. [Image #4] (Image…) blocked question
Chose: close
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-948 · 2026-11-17 · Answer to B-374: when i switch to an agent thats stopped to view the…
Context: B-374 (when i switch to an agent thats stopped to view the chat, it auto…) blocked question
Chose: close
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-949 · 2026-11-17 · Answer to B-375: the task dismiss buttons in the popover from the…
Context: B-375 (the task dismiss buttons in the popover from the toolbar dont work) blocked question
Chose: close
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-950 · 2026-11-17 · Answer to B-393: an agent with running tasks shouldnt show as finished…
Context: B-393 (an agent with running tasks shouldnt show as finished in the sidebar) blocked question
Chose: close
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-951 · 2026-11-17 · Answer to B-427: Takeover pill's "Give Back" click does nothing after…
Context: B-427 (Takeover pill's "Give Back" click does nothing after a Return commit in the browser pane) blocked question
Chose: close
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-952 · 2026-11-17 · B-218: Product name
Chose: Product name is the literal "Leo" in alerts, palette, popovers, accessibility labels and window titles
Why: P1
Commit: 6d81f197a 84fcfc5f1
Veto: [ ]

## D-953 · 2026-11-17 · B-218: Window title ghost
Chose: Kept the 👻 prefix in default window titles ("👻 Leo")
Why: P1
Commit: 6d81f197a 84fcfc5f1
Veto: [ ]

## D-954 · 2026-11-17 · B-218: Platform
Chose: Mac only; no "Ghostty" string in ios/ or Packages/
Why: Mac/iOS parity rule
Commit: 6d81f197a 84fcfc5f1
Veto: [ ]

## D-955 · 2026-11-18 · B-388: Platform
Chose: Mac test target only (macos/Tests/Leo); LeoKit's helper already defaults to 10 s and iOS is unaffected
Why: AUTONOMY: flake fixes are agent-decides
Commit: 0b7288ddb
Veto: [ ]

## D-956 · 2026-11-18 · B-388: Wait bound
Chose: Raise the Mac awaitCondition default bound from 1 s to 10 s for all callers, no sleeps, assertions unchanged
Why: AUTONOMY: fix at the cause
Commit: 0b7288ddb
Veto: [ ]

## D-957 · 2026-11-18 · B-371: Refuse on the client; never let the daemon auto-start from the compose…
Chose: Refuse on the client; never let the daemon auto-start from the composer (the daemon starts a stopped agent on POST)
Why: P2, D-724, item Out
Commit: 86e6a05e4 17b5ef323
Veto: [ ]

## D-958 · 2026-11-18 · B-371: Typing stays enabled; only send is gated and the draft is kept with a …
Chose: Typing stays enabled; only send is gated and the draft is kept with a notice
Why: P1
Commit: 86e6a05e4 17b5ef323
Veto: [ ]

## D-959 · 2026-11-18 · B-371: `.starting` sends; `.stopped`/`.unknown` refuse "isn't running"; `.res…
Chose: `.starting` sends; `.stopped`/`.unknown` refuse "isn't running"; `.restoring` refuses "still starting"
Why: P2
Commit: 86e6a05e4 17b5ef323
Veto: [ ]

## D-960 · 2026-11-18 · B-371: Mac only; iOS untouched (its send starts the agent and it has no Start…
Chose: Mac only; iOS untouched (its send starts the agent and it has no Start bar, D-723)
Why: Mac/iOS rule
Commit: 86e6a05e4 17b5ef323
Veto: [ ]

## D-961 · 2026-11-18 · B-371: Refusal notice withdrawn on agent switch and once the agent becomes se…
Chose: Refusal notice withdrawn on agent switch and once the agent becomes sendable
Why: P2
Commit: 86e6a05e4 17b5ef323
Veto: [ ]

## D-962 · 2026-11-18 · B-371: Send arrow dimmed while refused
Chose: Send arrow dimmed while refused
Why: P1/HIG
Commit: 86e6a05e4 17b5ef323
Veto: [ ]

## D-963 · 2026-11-18 · B-371: Composer for a stopped agent: send arrow disabled, placeholder "Start …
Chose: Composer for a stopped agent: send arrow disabled, placeholder "Start <name> to send a message"; Return shows a warning banner and keeps the draft
Why: P2
Commit: 86e6a05e4 17b5ef323
Veto: [ ]

## D-964 · 2026-11-18 · B-383: iOS only; Mac done in B-381, no LeoKit change since the Mac filters in…
Chose: iOS only; Mac done in B-381, no LeoKit change since the Mac filters in its own presentation
Why: AGENTS.md platform rule, D-743
Commit: c6d394aaa d661e76ff
Veto: [ ]

## D-965 · 2026-11-18 · B-383: Indeterminate task shows nothing on the iOS row (new iOS-side shownOnR…
Chose: Indeterminate task shows nothing on the iOS row (new iOS-side shownOnRow filter); determinate shows a static pie
Why: P2 calm, D-744
Commit: c6d394aaa d661e76ff
Veto: [ ]

## D-966 · 2026-11-18 · B-383: Other iOS spinners (agent-detail action row, pairing, chat image) left…
Chose: Other iOS spinners (agent-detail action row, pairing, chat image) left alone
Why: D-748
Commit: c6d394aaa d661e76ff
Veto: [ ]

## D-967 · 2026-11-18 · B-384: Mac only (iOS task-row spinner is B-383)
Chose: Mac only (iOS task-row spinner is B-383)
Why: AGENTS.md parity rule, D-743
Commit: 426e744ec
Veto: [ ]

## D-968 · 2026-11-18 · B-384: Indeterminate capsule task shows the static working dot, not a spinner…
Chose: Indeterminate capsule task shows the static working dot, not a spinner or an empty slot
Why: VISION 2 calm
Commit: 426e744ec
Veto: [ ]

## D-969 · 2026-11-18 · B-384: Stalled task shows the row's muted still pie (empty pie when there's n…
Chose: Stalled task shows the row's muted still pie (empty pie when there's no percent)
Why: VISION 2 calm
Commit: 426e744ec
Veto: [ ]

## D-970 · 2026-11-18 · B-382: Show Tasks sits right after "Open in New Window" in the agent row cont…
Chose: Show Tasks sits right after "Open in New Window" in the agent row context menu
Why: P1 (every action has a menu item, HIG)
Commit: 137053a69
Veto: [ ]

## D-971 · 2026-11-18 · B-382: Show Tasks is hidden, not disabled, when there is no task (sidesteps t…
Chose: Show Tasks is hidden, not disabled, when there is no task (sidesteps the B-329/B-335 menu-enablement quirks)
Why: P1
Commit: 137053a69
Veto: [ ]

## D-972 · 2026-11-18 · B-382: Show Tasks is shown even when an error or warning takes line 2, and fo…
Chose: Show Tasks is shown even when an error or warning takes line 2, and for indeterminate tasks
Why: item Note, VISION 1
Commit: 137053a69
Veto: [ ]

## D-973 · 2026-11-18 · B-382: Mac only (iOS has its own fleet task panel, Fleet+TaskPanel.swift)
Chose: Mac only (iOS has its own fleet task panel, Fleet+TaskPanel.swift)
Why: Mac/iOS parity rule
Commit: 137053a69
Veto: [ ]

## D-974 · 2026-11-18 · B-428: Mac only: AppKit address bar in the browser pane
Chose: Mac only: AppKit address bar in the browser pane
Why: D-925/D-929
Commit: 2f41ff8a9
Veto: [ ]

## D-975 · 2026-11-18 · B-351: Mac only: iOS already shows a refusal as an alert (D-779), and its sta…
Chose: Mac only: iOS already shows a refusal as an alert (D-779), and its stage display is deferred to B-396
Why: Mac/iOS parity rule
Commit: 235b7835b
Veto: [ ]

## D-976 · 2026-11-18 · B-351: Move errors wrap to two lines, then truncate; the tooltip is unchanged
Chose: Move errors wrap to two lines, then truncate; the tooltip is unchanged
Why: P2 Calm
Commit: 235b7835b
Veto: [ ]

## D-977 · 2026-11-18 · B-351: Only the .error detail wraps, to at most two lines; other details stay…
Chose: Only the .error detail wraps, to at most two lines; other details stay one line at a fixed height, so only an error can make a row grow
Why: P2 Calm, P6
Commit: 235b7835b
Veto: [ ]

## D-978 · 2026-11-18 · B-335: Mac only: AppKit menu parents get an action the window validates, foll…
Chose: Mac only: AppKit menu parents get an action the window validates, following B-329's Set Template pattern
Why: P1 Mac-native
Commit: 7d9914654
Veto: [ ]

## D-979 · 2026-11-18 · B-182: Mac only (iOS shows no terminal names)
Chose: Mac only (iOS shows no terminal names)
Why: Mac/iOS parity rule
Commit: 96ec8d240
Veto: [ ]

## D-980 · 2026-11-18 · B-182: After clearing a restored name, show 👻 until the terminal sends a titl…
Chose: After clearing a restored name, show 👻 until the terminal sends a title, matching Ghostty's startup fallback
Why: never invent a state
Commit: 96ec8d240
Veto: [ ]

## D-981 · 2026-11-18 · B-400: Open Ghostty Config gets a doc.text icon instead of none, since macOS …
Chose: Open Ghostty Config gets a doc.text icon instead of none, since macOS 26 menus show icons throughout
Why: P1
Commit: 32fe5cb62
Veto: [ ]

## D-982 · 2026-11-18 · B-400: Mac only, because iOS has no app menu
Chose: Mac only, because iOS has no app menu
Why: D-795, D-954
Commit: 32fe5cb62
Veto: [ ]

## D-983 · 2026-11-18 · B-400: Open Ghostty Config kept and not renamed
Chose: Open Ghostty Config kept and not renamed
Why: item Out
Commit: 32fe5cb62
Veto: [ ]

## D-984 · 2026-11-18 · B-299: Daemon row replaces Service on iOS; Service becomes its first section
Chose: Daemon row replaces Service on iOS; Service becomes its first section
Why: Mac/iOS parity (matches the Mac merge in settings-sidebar step 8)
Commit: b8b247cc8 91009b306 a9a4226ab e70af7f08 8d04f4ae7 766a75cc1 afd5efabb 49f5844bf
Veto: [ ]

## D-985 · 2026-11-18 · B-299: Delegation on the phone drills down (profiles → roles → cell editor sh…
Chose: Delegation on the phone drills down (profiles → roles → cell editor sheet) instead of a grid
Why: parity rule: shared logic, layout fits the screen
Commit: b8b247cc8 91009b306 a9a4226ab e70af7f08 8d04f4ae7 766a75cc1 afd5efabb 49f5844bf
Veto: [ ]

## D-986 · 2026-11-18 · B-299: iOS Settings row order follows the Mac sidebar minus Appearance (B-319…
Chose: iOS Settings row order follows the Mac sidebar minus Appearance (B-319)
Why: parity, P3
Commit: b8b247cc8 91009b306 a9a4226ab e70af7f08 8d04f4ae7 766a75cc1 afd5efabb 49f5844bf
Veto: [ ]

## D-987 · 2026-11-18 · B-299: "Edit on the web" uses public_urls[0], then the paired baseURL, then n…
Chose: "Edit on the web" uses public_urls[0], then the paired baseURL, then nothing
Why: P3
Commit: b8b247cc8 91009b306 a9a4226ab e70af7f08 8d04f4ae7 766a75cc1 afd5efabb 49f5844bf
Veto: [ ]

## D-988 · 2026-11-18 · B-299: Rename, copy and delete are swipe actions, held while edits are unsave…
Chose: Rename, copy and delete are swipe actions, held while edits are unsaved; edit sheets close only on Cancel or Save; hidden agents is one name per line; Add Role defaults to the first template
Why: reversible UI calls
Commit: b8b247cc8 91009b306 a9a4226ab e70af7f08 8d04f4ae7 766a75cc1 afd5efabb 49f5844bf
Veto: [ ]

## D-989 · 2026-11-18 · B-302: iOS only; reuse the form-screen pattern (keyboardLayoutGuide.usesBotto…
Chose: iOS only; reuse the form-screen pattern (keyboardLayoutGuide.usesBottomSafeArea = false, as in SchemaFormHost.swift) so the editor runs to the screen edge and UITextView insets clear the home indicator
Why: AUTONOMY bug fix
Commit: 2a7b603a4
Veto: [ ]

## D-990 · 2026-11-23 · Answer to B-324: Move, copy, and duplicate agents from the Mac and iOS…
Context: B-324 (Move, copy, and duplicate agents from the Mac and iOS apps) blocked question
Chose: accept your recommendation (yes ("B-324: go"): the plan also fixes the one gap test-first — a moved agent's row opened in a new window shows a dead Start prompt (LeoSidebarModel+StartPrompt.swift:39-53); 13 of 14 criteria are already met, iOS needs nothing)
Why: the owner's answer
Commit: b1761eee4 3e62f1bbb
Veto: n/a (owner)

## D-991 · 2026-11-23 · Answer to B-431: CI flake — Leo CI test-macos "Unit tests" hangs until…
Context: B-431 (CI flake — Leo CI test-macos "Unit tests" hangs until the 900s…) blocked question
Chose: close
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-992 · 2026-11-23 · Answer to B-432: CI flake — Leo iOS CI "App tests":…
Context: B-432 (CI flake — Leo iOS CI "App tests":…) blocked question
Chose: close
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-993 · 2026-11-23 · B-437: iOS only (the Mac app has no notch or side safe area)
Chose: iOS only (the Mac app has no notch or side safe area)
Why: Mac/iOS parity rule; consistent with D-989
Commit: c32801b6c
Veto: [ ]

## D-994 · 2026-11-23 · B-324: A moved row opened in a new window shows its chat, not a Start sheet
Chose: A moved row opened in a new window (⌘-click, ⌥-double-click) shows its chat, like a plain click, not a Start sheet
Why: VISION 2, 6
Commit: b1761eee4 3e62f1bbb
Veto: [ ]

## D-995 · 2026-11-23 · B-324: The chat bar on a moved row says it moved, with no Start button
Chose: The chat bar on a moved row reads "<name> moved to <host>." with no Start button
Why: VISION 2
Commit: b1761eee4 3e62f1bbb
Veto: [ ]

## D-996 · 2026-11-23 · B-324: The moved-row guard in go(to:) precedes the status check
Chose: The moved-row guard in go(to:) comes before the status check, so it covers every status
Why: VISION 2
Commit: b1761eee4 3e62f1bbb
Veto: [ ]

## D-997 · 2026-11-23 · B-441: Arrows and buttons step only in the full-window viewer
Chose: Arrows and header buttons step only in the full-window viewer; the pane viewer keeps its arrows
Why: principle 1 / principle 6
Commit: be1b94b97 ce0441d3e ec7c8a71b
Veto: [ ]

## D-998 · 2026-11-23 · B-441: Stepping stops at either end, no wrap
Chose: Stepping stops at either end, no wrap (as in Preview)
Why: principle 1
Commit: be1b94b97 ce0441d3e ec7c8a71b
Veto: [ ]

## D-999 · 2026-11-23 · B-441: View ▸ Previous Image / Next Image menu items
Chose: View ▸ Previous Image / Next Image added in this item, enabled exactly where the arrow keys step
Why: principle 1
Commit: be1b94b97 ce0441d3e ec7c8a71b
Veto: [ ]

## D-1000 · 2026-11-23 · B-441: Mac only; iOS already pages a message's images
Chose: Mac only: iOS already pages a message's images (ChatImagePageController), so nothing moves to LeoKit
Why: AGENTS.md parity rule
Commit: be1b94b97 ce0441d3e ec7c8a71b
Veto: [ ]

## D-1001 · 2026-11-23 · B-443: Mac only; iOS has no plugin settings or updater consumer, and the…
Chose: Mac only; iOS has no plugin settings or updater consumer, and the updater logic is already in LeoKit
Why: Mac/iOS parity rule
Commit: d5a444e50 2768f7b37 fc5a33d90 4fb9f0f72
Veto: [ ]

## D-1002 · 2026-11-23 · B-443: Each git plugin row shows "Follows “<ref>”" and a "Change…" link, not…
Chose: Each git plugin row shows "Follows “<ref>”" and a "Change…" link, not shown for bundled or dev plugins
Why: Keyboard-first, Mac-native
Commit: d5a444e50 2768f7b37 fc5a33d90 4fb9f0f72
Veto: [ ]

## D-1003 · 2026-11-23 · B-443: A stored `HEAD` reads as "the default branch", and an empty field…
Chose: A stored `HEAD` reads as "the default branch", and an empty field switches back to it
Why: Calm, attention-driven
Commit: d5a444e50 2768f7b37 fc5a33d90 4fb9f0f72
Veto: [ ]

## D-1004 · 2026-11-23 · B-443: Reuses the existing approval sheet
Chose: Reuses the existing approval sheet
Why: Local = remote; Everything through Leo
Commit: d5a444e50 2768f7b37 fc5a33d90 4fb9f0f72
Veto: [ ]

## D-1005 · 2026-11-23 · B-443: A declined ref change shows no message, same as a declined install
Chose: A declined ref change shows no message, same as a declined install
Why: Never invent a state
Commit: d5a444e50 2768f7b37 fc5a33d90 4fb9f0f72
Veto: [ ]

## D-1006 · 2026-11-23 · B-443: A same-commit ref switch refreshes the row without restarting the plugin
Chose: A same-commit ref switch refreshes the row without restarting the plugin
Why: Never invent a state
Commit: d5a444e50 2768f7b37 fc5a33d90 4fb9f0f72
Veto: [ ]

## D-1007 · 2026-11-23 · B-443: "Change…" stays an inline row button with no menu item or shortcut,…
Chose: "Change…" stays an inline row button with no menu item or shortcut, like Uninstall
Why: Keyboard-first, Mac-native
Commit: d5a444e50 2768f7b37 fc5a33d90 4fb9f0f72
Veto: [ ]

## D-1008 · 2026-11-24 · B-438: All machines move together as one Agents unit and keep…
Chose: All machines move together as one Agents unit and keep their Settings order
Why: P6
Commit: 528d8629f 701976cbc b861fd455 c1121bfc8 ae0dd9219 ffdb37a24 ebbdec925
Veto: [ ]

## D-1009 · 2026-11-24 · B-438: A drop takes the target header's slot; an accent line marks…
Chose: A drop takes the target header's slot; an accent line marks where it lands; no live reordering while hovering
Why: P1
Commit: 528d8629f 701976cbc b861fd455 c1121bfc8 ae0dd9219 ffdb37a24 ebbdec925
Veto: [ ]

## D-1010 · 2026-11-24 · B-438: No keyboard shortcut for moving sections (headers can't be…
Chose: No keyboard shortcut for moving sections (headers can't be focused; the context menu covers P1; a shortcut is a follow-up)
Why: P1
Commit: 528d8629f 701976cbc b861fd455 c1121bfc8 ae0dd9219 ffdb37a24 ebbdec925
Veto: [ ]

## D-1011 · 2026-11-24 · B-438: A hidden, disabled or uninstalled section keeps its saved…
Chose: A hidden, disabled or uninstalled section keeps its saved slot and returns to it; with no saved order the default stands
Why: P1/P6
Commit: 528d8629f 701976cbc b861fd455 c1121bfc8 ae0dd9219 ffdb37a24 ebbdec925
Veto: [ ]

## D-1012 · 2026-11-24 · B-438: The order is app-wide across windows, stored in the sidebar…
Chose: The order is app-wide across windows, stored in the sidebar preferences
Why: P6
Commit: 528d8629f 701976cbc b861fd455 c1121bfc8 ae0dd9219 ffdb37a24 ebbdec925
Veto: [ ]

## D-1013 · 2026-11-24 · B-438: Drag source sits on the title Button's label, because a…
Chose: Drag source sits on the title Button's label, because a Button swallows .onDrag
Why: P1
Commit: 528d8629f 701976cbc b861fd455 c1121bfc8 ae0dd9219 ffdb37a24 ebbdec925
Veto: [ ]

## D-1014 · 2026-11-24 · B-438: Removed the invisible placeholder row under a collapsed…
Chose: Removed the invisible placeholder row under a collapsed plugin section; a shared LeoPluginSectionListing drives both the drawn rows and the row count
Why: P6
Commit: 528d8629f 701976cbc b861fd455 c1121bfc8 ae0dd9219 ffdb37a24 ebbdec925
Veto: [ ]

## D-1015 · 2026-11-24 · B-439: "Files" = outline plus editor and plugin tabs as one unit;…
Chose: "Files" = outline plus editor and plugin tabs as one unit; "Browser" = the agent web-view tab
Why: P6
Commit: 556b22129 e8be92072 a3da0003e dfba6b0d0 73f35b630 81235c153
Veto: [ ]

## D-1016 · 2026-11-24 · B-439: Both panes default to the right, so layout is unchanged on…
Chose: Both panes default to the right, so layout is unchanged on upgrade
Why: P2
Commit: 556b22129 e8be92072 a3da0003e dfba6b0d0 73f35b630 81235c153
Veto: [ ]

## D-1017 · 2026-11-24 · B-439: Dock menu items enable only while Browser or Files has…
Chose: Dock menu items enable only while Browser or Files has focus, with the current edge checked; no toolbar item or Settings picker
Why: P1
Commit: 556b22129 e8be92072 a3da0003e dfba6b0d0 73f35b630 81235c153
Veto: [ ]

## D-1018 · 2026-11-24 · B-439: Both docks clamp at 200 pt; the editor's content minimum…
Chose: Both docks clamp at 200 pt; the editor's content minimum drops from 320 to 200
Why: P1
Commit: 556b22129 e8be92072 a3da0003e dfba6b0d0 73f35b630 81235c153
Veto: [ ]

## D-1019 · 2026-11-24 · B-439: An edge change applies live to every open window (one…
Chose: An edge change applies live to every open window (one app-wide store)
Why: P6
Commit: 556b22129 e8be92072 a3da0003e dfba6b0d0 73f35b630 81235c153
Veto: [ ]

## D-1020 · 2026-11-24 · B-439: After a move, focus returns to the moved pane
Chose: After a move, focus returns to the moved pane
Why: P1
Commit: 556b22129 e8be92072 a3da0003e dfba6b0d0 73f35b630 81235c153
Veto: [ ]

## D-1021 · 2026-11-24 · B-439: The right dock's remembered width is its tab strip's width;…
Chose: The right dock's remembered width is its tab strip's width; the outline keeps its own 180 pt minimum beside the strip
Why: P1
Commit: 556b22129 e8be92072 a3da0003e dfba6b0d0 73f35b630 81235c153
Veto: [ ]

## D-1022 · 2026-11-24 · B-439: The bottom dock sits under whatever the terminal column…
Chose: The bottom dock sits under whatever the terminal column shows, Chat included, and plain shell rows get it too
Why: P6
Commit: 556b22129 e8be92072 a3da0003e dfba6b0d0 73f35b630 81235c153
Veto: [ ]

## D-1023 · 2026-11-24 · B-439: With Files alone on the right, the outline takes the 200 pt…
Chose: With Files alone on the right, the outline takes the 200 pt dock minimum (fix round 1)
Why: P1
Commit: 556b22129 e8be92072 a3da0003e dfba6b0d0 73f35b630 81235c153
Veto: [ ]

## D-1024 · 2026-11-24 · B-442: Header pill reads "Moved to <host>" for a moved agent,…
Chose: Header pill reads "Moved to <host>" for a moved agent, outranking other states
Why: VISION 2
Commit: ee6f67417
Veto: [ ]

## D-1025 · 2026-11-24 · B-442: Composer stays editable on a moved agent; send is refused…
Chose: Composer stays editable on a moved agent; send is refused with a notice naming the host, no Start wording
Why: VISION 2
Commit: ee6f67417
Veto: [ ]

## D-1026 · 2026-11-24 · B-442: Mac only: the Mac composer and capsule views change, and…
Chose: Mac only: the Mac composer and capsule views change, and LeoChatSendGate lives in the app target, not LeoKit
Why: Mac/iOS parity rule
Commit: ee6f67417
Veto: [ ]

## D-1027 · 2026-11-24 · B-442: Moved state takes priority over every status in the…
Chose: Moved state takes priority over every status in the composer, send gate and header pill
Why: VISION 2 (consistent with D-995 and D-996)
Commit: ee6f67417
Veto: [ ]

## D-1028 · 2026-11-24 · B-444: Mac only; iOS has a separate viewer with no Escape key path
Chose: Mac only; iOS has a separate viewer with no Escape key path, so nothing moves to LeoKit
Why: principle 1
Commit: 4683730be
Veto: [ ]

## D-1029 · 2026-11-24 · B-440: Only the edge the pane isn't on shows a drop zone, so no…
Chose: Only the edge the pane isn't on shows a drop zone, so no zone ever does nothing
Why: P2
Commit: 8509119b7 10a0d4202 e1380172e
Veto: [ ]

## D-1030 · 2026-11-24 · B-440: The zone previews where the pane lands (half the terminal…
Chose: The zone previews where the pane lands (half the terminal along that edge), faint over the terminal and accent-filled while armed; a drop elsewhere slides the tab back
Why: P1
Commit: 8509119b7 10a0d4202 e1380172e
Veto: [ ]

## D-1031 · 2026-11-24 · B-440: A drag starts only after a 4 pt threshold; a click still…
Chose: A drag starts only after a 4 pt threshold; a click still selects at once
Why: P1
Commit: 8509119b7 10a0d4202 e1380172e
Veto: [ ]

## D-1032 · 2026-11-24 · B-440: Drags never leave the app: the pasteboard carries only a…
Chose: Drags never leave the app: the pasteboard carries only a private type, never text or a file URL, so the terminal can't paste it
Why: P1
Commit: 8509119b7 10a0d4202 e1380172e
Veto: [ ]

## D-1033 · 2026-11-24 · B-440: Dropping calls the same LeoPaneDockController.move as the…
Chose: Dropping calls the same LeoPaneDockController.move as the menu, so there is no second dock path
Why: P6
Commit: 8509119b7 10a0d4202 e1380172e
Veto: [ ]

## D-1034 · 2026-11-25 · Answer to B-445: Right-click on a chat image misses after a send…
Context: B-445 (Right-click on a chat image misses after a send (reply shifts scroll)) blocked question
Chose: accept your recommendation (close)
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-1035 · 2026-11-25 · B-453: Mac only (iOS has no composer placeholder or send-gate logic)
Chose: Mac only (iOS has no composer placeholder or send-gate logic)
Why: Mac+iOS rule
Commit: ddf9e0d49
Veto: [ ]

## D-1036 · 2026-11-25 · B-453: Restoring composer says "<name> is still starting"
Chose: Wording "<name> is still starting" repeats the daemon-reported state and matches the refusal and the Start bar
Why: VISION 2
Commit: ddf9e0d49
Veto: [ ]

## D-1037 · 2026-11-25 · B-447: Fix in product Ghostty.moveFocus, not the test fixtures
Chose: Fix in product `Ghostty.moveFocus`, not the test fixtures; the first plan's premise (fixture windows never get a display cycle) was disproved at step 0
Why: AUTONOMY: bug/flake fixes are the agent's call
Commit: aa2582d32 e961c85ca
Veto: [ ]

## D-1038 · 2026-11-25 · B-447: Newest landed focus move wins per window
Chose: Newest landed move wins per window, decided when the retry lands; retry delays stay 50/100/200/400 ms
Why: Engineering: fix flakes at the cause
Commit: aa2582d32 e961c85ca
Veto: [ ]

## D-1039 · 2026-11-25 · B-447: Stamp a window only when makeFirstResponder succeeds
Chose: A window is stamped only when makeFirstResponder succeeds, so a refused move doesn't block older retries
Why: smallest rule that keeps chat routing as it was
Commit: aa2582d32 e961c85ca
Veto: [ ]

## D-1040 · 2026-11-25 · B-447: No heavy around the verify-lock wait
Chose: Dropped `heavy` around the verify-lock wait, kept it around xcodebuild (its idle killer fired during the wait)
Why: verify mechanics
Commit: aa2582d32 e961c85ca
Veto: [ ]

## D-1041 · 2026-11-25 · B-447: Mac only (AppKit first-responder code)
Chose: Mac only (AppKit first-responder code; iOS has no moveFocus)
Why: Platform principle
Commit: aa2582d32 e961c85ca
Veto: [ ]

## D-1042 · 2026-11-25 · B-456: Any single snake_case token is an inbox sentinel
Chose: Treat any single snake_case token (one letter case, contains an underscore) as a sentinel, not a fixed list; a one-word real result like build_failed also falls back to "Finished"
Why: VISION 2 Calm
Commit: 59184dcea e76c3dc17
Veto: [ ]

## D-1043 · 2026-11-25 · B-456: Fix in LeoKit LeoInbox derivation only
Chose: Fix in LeoKit LeoInbox derivation only, no app changes; Mac headline and iOS card already fall back to "Finished" for a nil result
Why: Mac+iOS rule
Commit: 59184dcea e76c3dc17
Veto: [ ]

## D-1044 · 2026-11-25 · B-458: Full-window chat images setting is off by default
Chose: Default off, so nothing changes until the owner opts in
Why: AUTONOMY (defaults)
Commit: 46edcf927
Veto: [ ]

## D-1045 · 2026-11-25 · B-458: Toggle lives in Settings ▸ General, new Chat section
Chose: Plain toggle in the existing Settings ▸ General page, new "Chat" section
Why: VISION 1 / HIG
Commit: 46edcf927
Veto: [ ]

## D-1046 · 2026-11-25 · B-458: Full-window chat images setting is Mac only
Chose: Mac only; iOS already opens chat images in a gallery viewer (ChatPresentation.swift:46)
Why: Leo Mac+iOS rule
Commit: 46edcf927
Veto: [ ]

## D-1047 · 2026-11-27 · Answer to B-465: Needs-you Inbox — dismiss blocked items
Context: B-465 (Needs-you Inbox — dismiss blocked items) blocked question
Chose: accept your recommendation (yes — ship plain Dismiss now; split "Dismiss & cancel ask" into a follow-up that needs a client-callable withdraw route from the leo daemon)
Why: the owner's answer
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: n/a (owner)

## D-1048 · 2026-11-27 · B-465: Dismissal reuses the synced seen mark (`seen_at` >=…
Chose: Dismissal reuses the synced seen mark (`seen_at` >= `dismissAt`), no daemon change
Why: VISION 3, Mac+iOS rule
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: [ ]

## D-1049 · 2026-11-27 · B-465: Opening or viewing never marks a blocked agent seen,…
Chose: Opening or viewing never marks a blocked agent seen, and the gate fails closed while data is still loading
Why: VISION 2
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: [ ]

## D-1050 · 2026-11-27 · B-465: A partial seed does not count as "loaded";…
Chose: A partial seed does not count as "loaded"; `LeoOpenAsks.markLoaded(host:)` is called on the old-daemon "no route" result
Why: VISION 2
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: [ ]

## D-1051 · 2026-11-27 · B-465: A dismissed item leaves the list, badge and "Needs…
Chose: A dismissed item leaves the list, badge and "Needs you" count, while the sidebar and Dock still show the daemon's needs-input state
Why: VISION 2
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: [ ]

## D-1052 · 2026-11-27 · B-465: Stopped agents contribute nothing to the inbox,…
Chose: Stopped agents contribute nothing to the inbox, finished ones included, in one LeoKit rule
Why: VISION 2
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: [ ]

## D-1053 · 2026-11-27 · B-465: Mac: ⌫ dismisses a blocked row; Agents ▸ "Dismiss…
Chose: Mac: ⌫ dismisses a blocked row; Agents ▸ "Dismiss from Inbox" has no plain-key equivalent, so Delete is never taken from text fields
Why: VISION 1
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: [ ]

## D-1054 · 2026-11-27 · B-465: iOS: full swipe plus a visible Dismiss button plus a…
Chose: iOS: full swipe plus a visible Dismiss button plus a context-menu item
Why: Mac+iOS rule
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: [ ]

## D-1055 · 2026-11-27 · B-465: Local mode stores the ask time (`Mark.at`), so a new…
Chose: Local mode stores the ask time (`Mark.at`), so a new ask in the same turn resurfaces on older daemons
Why: acceptance criterion
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: [ ]

## D-1056 · 2026-11-27 · B-465: iOS launch chip counts `inbox.blocked`, so an…
Chose: iOS launch chip counts `inbox.blocked`, so an all-dismissed launch lands on All
Why: VISION 2
Commit: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923
Veto: [ ]

## D-1057 · 2026-11-27 · B-461: pin the width through the session's own…
Chose: pin the width through the session's own setPreferredWidth and restore the host default in the fixture, following its savedPosition pattern
Why: test infrastructure, agent-decided per AUTONOMY
Commit: 3bea12625
Veto: [ ]

## D-1058 · 2026-11-27 · B-461: Mac only, iOS unaffected
Chose: Mac only, iOS unaffected
Why: Mac/iOS parity rule
Commit: 3bea12625
Veto: [ ]

## D-1059 · 2026-11-28 · B-470: both platforms (Mac + iOS), shared…
Chose: both platforms (Mac + iOS), shared LeoChatThumbnailLoader in LeoKit, view glue per app
Why: AGENTS.md Mac/iOS rule
Commit: 0babd239f 2dedde1eb
Veto: [ ]

## D-1060 · 2026-11-28 · B-470: added LeoChatImageLayout.thumbnailMaxPixel so tall…
Chose: added LeoChatImageLayout.thumbnailMaxPixel so tall aspect-fill crops don't blur
Why: VISION 2 calm UI, agent-decided
Commit: 0babd239f 2dedde1eb
Veto: [ ]

## D-1061 · 2026-11-28 · B-470: LeoChatThumbnailLoader.shared is the app-wide cache; Mac…
Chose: LeoChatThumbnailLoader.shared is the app-wide cache; Mac views take an injectable loader
Why: agent-decided implementation
Commit: 0babd239f 2dedde1eb
Veto: [ ]

## D-1062 · 2026-11-28 · B-470: unknown display scale (<=0 or non-finite) falls back to…
Chose: unknown display scale (<=0 or non-finite) falls back to 2x in the loader
Why: agent-decided implementation
Commit: 0babd239f 2dedde1eb
Veto: [ ]

## D-1063 · 2026-11-28 · B-471: iOS only: the Mac chat path doesn't use this diffable…
Chose: iOS only: the Mac chat path doesn't use this diffable data source or ChatThread
Why: repo Mac/iOS rule
Commit: f72c22b9e e61938daa
Veto: [ ]

## D-1064 · 2026-11-28 · B-471: ChatRowSignature lives in LeoFeatures, not LeoKit,…
Chose: ChatRowSignature lives in LeoFeatures, not LeoKit, because it depends on ChatThread.AttachmentFile
Why: repo shared-logic rule
Commit: f72c22b9e e61938daa
Veto: [ ]

## D-1065 · 2026-11-28 · B-471: Capping/windowing of older pages split out to B-484…
Chose: Capping/windowing of older pages split out to B-484 (needs scroll-anchoring/hasMore design)
Why: AUTONOMY small scope cut
Commit: f72c22b9e e61938daa
Veto: [ ]

## D-1066 · 2026-11-28 · B-469: sleeper-based 1 s cooldown rather than now() (harnesses…
Chose: sleeper-based 1 s cooldown rather than now() (harnesses pin now to 0)
Why: AUTONOMY implementation approach
Commit: 72a030813 afcb73a84
Veto: [ ]

## D-1067 · 2026-11-28 · B-469: Mac only: the sidebar feed is Mac-only code
Chose: Mac only: the sidebar feed is Mac-only code
Why: repo rule
Commit: 72a030813 afcb73a84
Veto: [ ]

## D-1068 · 2026-11-28 · B-469: No event-payload row patching: metadata stays from whole…
Chose: No event-payload row patching: metadata stays from whole /state snapshots (D-074)
Why: VISION 2
Commit: 72a030813 afcb73a84
Veto: [ ]

## D-1069 · 2026-11-28 · B-473: reject negative hex chunk sizes (e.g. "-5") as…
Chose: reject negative hex chunk sizes (e.g. "-5") as malformed, a second trap path found while fixing
Why: AUTONOMY bug fixes
Commit: 5b53b2ee9
Veto: [ ]

## D-1070 · 2026-11-28 · B-473: Both Mac + iOS (shared LeoKit code, no UI change)
Chose: Both Mac + iOS (shared LeoKit code, no UI change)
Why: repo parity rule
Commit: 5b53b2ee9
Veto: [ ]

## D-1071 · 2026-11-28 · B-474: Both Mac + iOS: shared LeoKit transport code, no UI change
Chose: Both Mac + iOS: shared LeoKit transport code, no UI change
Why: VISION 3
Commit: a982026c0
Veto: [ ]

## D-1072 · 2026-11-28 · B-474: Reconnect behavior untouched; Retry stays manual
Chose: Reconnect behavior untouched; Retry stays manual
Why: D-048 / VISION 5
Commit: a982026c0
Veto: [ ]

## D-1073 · 2026-11-28 · B-474: Per-task URLSessionDataDelegate chunk stream instead of…
Chose: Per-task URLSessionDataDelegate chunk stream instead of AsyncBytes.lines, which drops the blank lines that end SSE events
Why: AUTONOMY implementation approach
Commit: a982026c0
Veto: [ ]

## D-1074 · 2026-11-28 · B-475: keep the existing auto-reconnect, reset its backoff only after a stable stream
Chose: Fix B-475 as reported — reset the reconnect backoff only after the stream has stayed up N seconds, so a crash-looping daemon backs off instead of being hit ~1/s. Don't remove the iOS/remote auto-reconnect here.
Why: VISION 5 (manual recovery, never timers): this shrinks an existing loop and adds none; removing auto-reconnect from iOS/remote paths would be a behavior/direction change that's the owner's call.
Commit: d30325b45 0697c69c5 451adecf2
Veto: [ ]

## D-1075 · 2026-11-28 · B-475: Both Mac and iOS: shared LeoKit transport code plus the…
Chose: Both Mac and iOS: shared LeoKit transport code plus the iOS Fleet reducer
Why: AGENTS.md parity rule
Commit: d30325b45 0697c69c5 451adecf2
Veto: [ ]

## D-1076 · 2026-11-28 · B-475: Backoff resets only after the stream has stayed up 30 s…
Chose: Backoff resets only after the stream has stayed up 30 s past its hello (injected clock, LeoReconnectBackoff)
Why: AUTONOMY implementation approach
Commit: d30325b45 0697c69c5 451adecf2
Veto: [ ]

## D-1077 · 2026-11-28 · B-475: Mac local socket (LeoSocketActivityClient) untouched:…
Chose: Mac local socket (LeoSocketActivityClient) untouched: manual Retry
Why: D-048
Commit: d30325b45 0697c69c5 451adecf2
Veto: [ ]

## D-1078 · 2026-11-28 · B-475: iOS Fleet uses a cancellable timer on the injected…
Chose: iOS Fleet uses a cancellable timer on the injected continuousClock, cancelled on drop, scene-inactive, re-pair and remove
Why: AUTONOMY implementation approach
Commit: d30325b45 0697c69c5 451adecf2
Veto: [ ]

## D-1079 · 2026-11-28 · B-472: iOS only; the Mac chat path uses its own FileReader;…
Chose: iOS only; the Mac chat path uses its own FileReader; shared logic in LeoKit
Why: repo Mac/iOS rule
Commit: e0125f142 0f8bccf8d db37e0cc3 ed7fde3e5
Veto: [ ]

## D-1080 · 2026-11-28 · B-472: Kept the existing 50 MB cap, now checked before any…
Chose: Kept the existing 50 MB cap, now checked before any bytes are copied
Why: AUTONOMY bug fix approach
Commit: e0125f142 0f8bccf8d db37e0cc3 ed7fde3e5
Veto: [ ]

## D-1081 · 2026-11-28 · B-472: Folders and packages picked through Files are refused at…
Chose: Folders and packages picked through Files are refused at pick time with "<name> is a folder, not a file."
Why: AUTONOMY (sending a folder never worked)
Commit: e0125f142 0f8bccf8d db37e0cc3 ed7fde3e5
Veto: [ ]

## D-1082 · 2026-11-28 · B-472: Pasted and camera images stay in memory but get the cap…
Chose: Pasted and camera images stay in memory but get the cap check at attach time
Why: AUTONOMY (pasteboard bounds their size)
Commit: e0125f142 0f8bccf8d db37e0cc3 ed7fde3e5
Veto: [ ]

## D-1083 · 2026-11-28 · B-472: Document picker's temp copy is deleted after copying…
Chose: Document picker's temp copy is deleted after copying (picker uses asCopy)
Why: AUTONOMY
Commit: e0125f142 0f8bccf8d db37e0cc3 ed7fde3e5
Veto: [ ]

## D-1084 · 2026-11-28 · B-477: Idle cadence is 1 s with 100 ms leeway rather than…
Chose: Idle cadence is 1 s with 100 ms leeway rather than pausing the timer (a pause would starve the idle-CPU and memory checks)
Why: AUTONOMY bug-fix approach
Commit: d7a1c14b7 0efb8a6cc
Veto: [ ]

## D-1085 · 2026-11-28 · B-477: Poll intervals are configurable on the host connection…
Chose: Poll intervals are configurable on the host connection so tests can shrink them
Why: AUTONOMY test infrastructure
Commit: d7a1c14b7 0efb8a6cc
Veto: [ ]

## D-1086 · 2026-11-28 · B-477: Mac only (iOS has no plugin host); policy in LeoKit,…
Chose: Mac only (iOS has no plugin host); policy in LeoKit, timer glue in the app
Why: repo Mac+iOS rule
Commit: d7a1c14b7 0efb8a6cc
Veto: [ ]

## D-1087 · 2026-11-28 · B-476: Mac only for timeline, rows and text-cache work; iOS…
Chose: Mac only for timeline, rows and text-cache work; iOS ChatThread already binary-inserts (B-471, D-1063)
Why: AGENTS.md parity rule
Commit: 0199fc386 a42b9428e 38fffd50b dd54ecf8e 37bb1e4b6 6d7684130
Veto: [ ]

## D-1088 · 2026-11-28 · B-476: Link-scan fix is in shared LeoKit, reaching Mac and iOS
Chose: Link-scan fix is in shared LeoKit, reaching Mac and iOS
Why: AGENTS.md parity rule
Commit: 0199fc386 a42b9428e 38fffd50b dd54ecf8e 37bb1e4b6 6d7684130
Veto: [ ]

## D-1089 · 2026-11-28 · B-476: History cap left out (needs scroll-anchoring/hasMore…
Chose: History cap left out (needs scroll-anchoring/hasMore design; folded into B-484)
Why: AUTONOMY small scope cut, D-1065
Commit: 0199fc386 a42b9428e 38fffd50b dd54ecf8e 37bb1e4b6 6d7684130
Veto: [ ]

## D-1090 · 2026-11-28 · B-476: Attributed-text cache keyed by text, app-wide static,…
Chose: Attributed-text cache keyed by text, app-wide static, one cache per bubble side
Why: AUTONOMY implementation approach
Commit: 0199fc386 a42b9428e 38fffd50b dd54ecf8e 37bb1e4b6 6d7684130
Veto: [ ]

## D-1091 · 2026-11-28 · B-476: Scale tests use wall-clock budgets (timeline 1 s, link…
Chose: Scale tests use wall-clock budgets (timeline 1 s, link scan 4 s) with wide margins
Why: AUTONOMY test infrastructure
Commit: 0199fc386 a42b9428e 38fffd50b dd54ecf8e 37bb1e4b6 6d7684130
Veto: [ ]

## D-1092 · 2026-11-28 · B-476: Merges of more than 16 messages still use one sort
Chose: Merges of more than 16 messages still use one sort
Why: AUTONOMY implementation approach
Commit: 0199fc386 a42b9428e 38fffd50b dd54ecf8e 37bb1e4b6 6d7684130
Veto: [ ]

## D-1093 · 2026-11-29 · B-478: Mac only; iOS has no SwiftUI voice-note row
Chose: Mac only; iOS has no SwiftUI voice-note row
Why: repo Mac+iOS rule
Commit: 51aeff120
Veto: [ ]

## D-1094 · 2026-11-29 · B-478: Schedule stays in the Mac app target, not LeoKit, since…
Chose: Schedule stays in the Mac app target, not LeoKit, since it is SwiftUI-only
Why: repo Mac+iOS rule
Commit: 51aeff120
Veto: [ ]

## D-1095 · 2026-11-29 · B-478: Custom TimelineSchedule instead of an if-isPlaying…
Chose: Custom TimelineSchedule instead of an if-isPlaying branch, so the cadence is unit-testable
Why: AUTONOMY implementation approach
Commit: 51aeff120
Veto: [ ]

## D-1096 · 2026-11-29 · B-479: Mac only: the single-instance gate is Mac-only, iOS has none
Chose: Mac only: the single-instance gate is Mac-only, iOS has none
Why: AGENTS.md parity rule
Commit: 1b139a93d 603d8f804 61b4ea2de ba11075d4
Veto: [ ]

## D-1097 · 2026-11-29 · B-479: Separate "Leo can't start yet" alert; Keep Waiting is…
Chose: Separate "Leo can't start yet" alert; Keep Waiting is the default so Return never kills; Keep Waiting, Quit and Force Quit
Why: VISION 5, nothing decided on a timer
Commit: 1b139a93d 603d8f804 61b4ea2de ba11075d4
Veto: [ ]

## D-1098 · 2026-11-29 · B-479: Alert closes and the launch continues when the old copy…
Chose: Alert closes and the launch continues when the old copy exits while it is shown
Why: VISION 2, real exit event
Commit: 1b139a93d 603d8f804 61b4ea2de ba11075d4
Veto: [ ]

## D-1099 · 2026-11-29 · B-479: Force Quit re-runs the lock attempt and kills only while…
Chose: Force Quit re-runs the lock attempt and kills only while the lock is still held and marked by the same pid, plus owner and bundle checks
Why: AUTONOMY implementation approach
Commit: 1b139a93d 603d8f804 61b4ea2de ba11075d4
Veto: [ ]

## D-1100 · 2026-11-29 · B-479: Wait stays on the main thread before launch (moving it…
Chose: Wait stays on the main thread before launch (moving it needs a run loop before NSApplicationMain)
Why: AUTONOMY implementation approach
Commit: 1b139a93d 603d8f804 61b4ea2de ba11075d4
Veto: [ ]

## D-1101 · 2026-11-29 · B-480: Reused LeoActivityCoalescer (latest event per agent)…
Chose: Reused LeoActivityCoalescer (latest event per agent) instead of new dedupe
Why: AUTONOMY implementation approach
Commit: f8530e444
Veto: [ ]

## D-1102 · 2026-11-29 · B-480: Mac only (sidebar feed is Mac-only code)
Chose: Mac only (sidebar feed is Mac-only code)
Why: AGENTS.md parity rule
Commit: f8530e444
Veto: [ ]

## D-1103 · 2026-11-29 · B-480: Retry stays manual, no timers added
Chose: Retry stays manual, no timers added
Why: D-048 / VISION 5
Commit: f8530e444
Veto: [ ]

## D-1104 · 2026-11-29 · B-482: iOS only: ChatList is the iOS TCA feature, Mac has no…
Chose: iOS only: ChatList is the iOS TCA feature, Mac has no equivalent
Why: AGENTS.md parity rule
Commit: a394e10cc
Veto: [ ]

## D-1105 · 2026-11-29 · B-481: Mac only: LeoTunnel and its ssh Process are Mac-app code
Chose: Mac only: LeoTunnel and its ssh Process are Mac-app code
Why: AGENTS.md parity rule
Commit: dca5d8387 807bd4d68
Veto: [ ]

## D-1106 · 2026-11-29 · B-481: Helper LeoTunnelProcess.terminateOffCooperativePool()…
Chose: Helper LeoTunnelProcess.terminateOffCooperativePool() replaces LeoMachineConnection.terminate so the GCD hop lives in one place
Why: AUTONOMY implementation approach
Commit: dca5d8387 807bd4d68
Veto: [ ]

## D-1107 · 2026-11-29 · B-481: onCancel only queues termination on GCD; the catch block…
Chose: onCancel only queues termination on GCD; the catch block still awaits the confirmed exit, so start() never throws with a live child
Why: AUTONOMY bug fix
Commit: dca5d8387 807bd4d68
Veto: [ ]

## D-1108 · 2026-11-29 · B-481: Removed the unreachable terminate-now branch in…
Chose: Removed the unreachable terminate-now branch in launchProcess (reviewer confirmed dead)
Why: AUTONOMY
Commit: dca5d8387 807bd4d68
Veto: [ ]

## D-1109 · 2026-12-03 · B-485: Keep the 1 s cooldown measured from the refresh request,…
Chose: Keep the 1 s cooldown measured from the refresh request, same shape as B-469's /state cooldown (D-1066)
Why: AUTONOMY implementation approach
Commit: db79ef6d9 325b25944 7321ab117
Veto: [ ]

## D-1110 · 2026-12-03 · B-485: No change to fetchActivityState: it runs only on recovery,…
Chose: No change to fetchActivityState: it runs only on recovery, never on the flapping path
Why: AUTONOMY implementation approach
Commit: db79ef6d9 325b25944 7321ab117
Veto: [ ]

## D-1111 · 2026-12-03 · B-485: Mac only: the sidebar feed is Mac-only code; iOS…
Chose: Mac only: the sidebar feed is Mac-only code; iOS Fleet.swift doesn't have this bug (D-1067)
Why: repo rule
Commit: db79ef6d9 325b25944 7321ab117
Veto: [ ]

## D-1112 · 2026-12-03 · B-485: Red repro in its own test file so the red proof leaves the…
Chose: Red repro in its own test file so the red proof leaves the lane's history untouched
Why: AUTONOMY test infra
Commit: db79ef6d9 325b25944 7321ab117
Veto: [ ]

## D-1113 · 2026-12-03 · B-485: Accepted risk: over a slow link a list fetch longer than 1…
Chose: Accepted risk: over a slow link a list fetch longer than 1 s makes event-driven refetches run back to back; at most one in flight, starts ≥1 s apart (same bound as B-469)
Why: VISION 3
Commit: db79ef6d9 325b25944 7321ab117
Veto: [ ]

## D-1114 · 2026-12-03 · B-492: Mac only (iOS chat has its own composer/TCA reducers and…
Chose: Mac only (iOS chat has its own composer/TCA reducers and already focuses its composer on Reply)
Why: repo Mac/iOS rule
Commit: 3c4f011cf
Veto: [ ]

## D-1115 · 2026-12-03 · B-492: Window-scoped `replyToChatMessage` environment action, not…
Chose: Window-scoped `replyToChatMessage` environment action, not a model-level focus counter; only the clicked window gets the focus request
Why: AUTONOMY (agent call), VISION 1
Commit: 3c4f011cf
Veto: [ ]

## D-1116 · 2026-12-03 · B-493: LeoPluginUsageSnapshot.session always sends tokens and…
Chose: LeoPluginUsageSnapshot.session always sends tokens and omits only costUsd when unreported
Why: VISION 2 (no fake $0; a reported 0 is kept)
Commit: 54e895bcb
Veto: [ ]

## D-1117 · 2026-12-03 · B-493: an implausible cost also keeps tokens and drops only the…
Chose: an implausible cost also keeps tokens and drops only the cost
Why: AUTONOMY bug-fix call
Commit: 54e895bcb
Veto: [ ]

## D-1118 · 2026-12-03 · B-493: SDK costUsd made optional and Status plugin hides the cost…
Chose: SDK costUsd made optional and Status plugin hides the cost when absent, to avoid "$NaN"
Why: AUTONOMY bug-fix call
Commit: 54e895bcb
Veto: [ ]

## D-1119 · 2026-12-03 · B-493: rebuilt and committed the tracked bundle main.js; npm ci…
Chose: rebuilt and committed the tracked bundle main.js; npm ci from the existing lockfile (no new deps)
Why: AUTONOMY implementation call
Commit: 54e895bcb
Veto: [ ]

## D-1120 · 2026-12-03 · B-493: Mac only; the change sits in LeoKit but iOS has no plugin…
Chose: Mac only; the change sits in LeoKit but iOS has no plugin host
Why: AGENTS.md parity rule
Commit: 54e895bcb
Veto: [ ]

## D-1121 · 2026-12-03 · B-494: Skip stopped agents in the Dock count…
Chose: Skip stopped agents in the Dock count (`overlayingAttention`) rather than letting any action clear it
Why: VISION 2 (no badge for a state the user can't act on); consistent with D-1051/D-1052
Commit: 93a8bf52a
Veto: [ ]

## D-1122 · 2026-12-03 · B-494: Mac only — iOS sets no app-icon badge; its Chats tab badge…
Chose: Mac only — iOS sets no app-icon badge; its Chats tab badge comes from the inbox, which already drops stopped agents (D-1052)
Why: repo Mac/iOS rule
Commit: 93a8bf52a
Veto: [ ]

## D-1123 · 2026-12-03 · B-494: Left the sidebar row badge for stopped agents alone
Chose: Left the sidebar row badge for stopped agents alone
Why: out of scope
Commit: 93a8bf52a
Veto: [ ]

## D-1124 · 2026-12-03 · B-497: Installed but signed-out agent anchors the setup plan,…
Chose: Installed but signed-out agent anchors the setup plan, ranked below signed-in; only "none installed" blocks Continue
Why: VISION 2 (no invented state)
Commit: 5ce6f0d98
Veto: [ ]

## D-1125 · 2026-12-03 · B-497: Copy-only UI change (step text says sign-in can wait);…
Chose: Copy-only UI change (step text says sign-in can wait); per-row "Sign in…" kept
Why: stop list (no feature removed)
Commit: 5ce6f0d98
Veto: [ ]

## D-1126 · 2026-12-03 · B-497: Platform = Mac only, because iOS has no setup/onboarding…
Chose: Platform = Mac only, because iOS has no setup/onboarding flow; logic lives in LeoKit
Why: AGENTS.md parity rule
Commit: 5ce6f0d98
Veto: [ ]

## D-1127 · 2026-12-03 · B-505: Replace the hard-coded 1000 pt side-by-side threshold with…
Chose: Replace the hard-coded 1000 pt side-by-side threshold with 480+1+320 = 801 and keep chat covering below that; reverses d62879ff6's replace-below-1000 behaviour, as the report asks
Why: AUTONOMY (bug-fix approach is an agent call)
Commit: 015522c41
Veto: [ ]

## D-1128 · 2026-12-03 · B-505: Mac only; iOS has no side-by-side chat
Chose: Mac only; iOS has no side-by-side chat
Why: Mac/iOS parity rule
Commit: 015522c41
Veto: [ ]

## D-1129 · 2026-12-03 · B-504: Grid tiles, chips and cards claim their own secondary clicks…
Chose: Grid tiles, chips and cards claim their own secondary clicks via a new `LeoSecondaryClickMenu` (`NSHostingMenu`, macOS 14.4+); list rows keep `.contextMenu`
Why: AUTONOMY (bug-fix implementation approach is an agent call)
Commit: 9100c1875
Veto: [ ]

## D-1130 · 2026-12-03 · B-504: Mac only; iOS builds menus per collection-view item
Chose: Mac only: iOS builds its tile, chip and card menus per `UICollectionView` item, so it has no shared-list-row bug (confirmed from code, not on a device); nothing to put in LeoKit
Why: Mac/iOS parity rule
Commit: 9100c1875
Veto: [ ]

## D-1131 · 2026-12-03 · B-496: Both Mac and iOS; shared logic in LeoKit
Chose: Both Mac and iOS: shared LeoControlWire, availability, copy and denial check in LeoKit; Mac only swaps to the shared types, iOS gets the new UI
Why: AGENTS.md parity rule
Commit: 8ce3fa330
Veto: [ ]

## D-1132 · 2026-12-03 · B-496: iOS inline feedback for the four control verbs
Chose: iOS shows inline feedback for all four control verbs; start, stop and restart keep their alerts
Why: AUTONOMY (implementation approach is an agent call)
Commit: a6ffdedf1
Veto: [ ]

## D-1133 · 2026-12-03 · B-496: Compact unconfirmed, Clear confirmed, Interrupt keeps its confirmation
Chose: Compact runs without a confirmation, as on Mac; Clear is behind a confirmation; iOS Interrupt keeps its existing confirmation
Why: AUTONOMY (implementation approach); B-262 Mac parity
Commit: d69360543
Veto: [ ]

## D-1134 · 2026-12-03 · B-496: Denied token held per agent screen until Retry
Chose: A denied token is held per agent screen and cleared only by a manual Retry
Why: VISION 2
Commit: d69360543
Veto: [ ]

## D-1135 · 2026-12-03 · B-496: Prompt box is a one-line top section of agent detail
Chose: The prompt box is its own section at the top of agent detail: one line, with Send and Return to send
Why: VISION 4
Commit: a6ffdedf1
Veto: [ ]

## D-1136 · 2026-12-03 · B-496: Prompt box shown for any agent, disabled unless running
Chose: The prompt box shows for any agent on the daemon but is disabled unless the agent is running
Why: VISION 2
Commit: b9bc82854
Veto: [ ]

## D-1137 · 2026-12-03 · B-496: Interrupt not gated on agent_control
Chose: Interrupt is not gated on `agent_control`, so it stays on iOS as before
Why: nothing removed; B-262 parity
Commit: 8ce3fa330
Veto: [ ]

## D-1138 · 2026-12-03 · Answer to B-486: iOS app target fails to build on Xcode 27.2 (WebKit…
Context: B-486 (iOS app target fails to build on Xcode 27.2 (WebKit geolocation delegate)) blocked question
Chose: accept your recommendation (retry next run as a re-verify of that commit)
Why: the owner's answer
Commit: 58eca3bfd 3664b5e85 3d2c6034e
Veto: n/a (owner)

## D-1139 · 2026-12-03 · Answer to B-500: increase chat file size limit
Context: B-500 (increase chat file size limit) blocked question
Chose: drop
Why: the owner's answer
Commit:
Veto: n/a (owner)

## D-1140 · 2026-12-03 · Answer to B-506: agents havent really been using the leo app task…
Context: B-506 (agents havent really been using the leo app task function well…) blocked question
Chose: accept your recommendation (send it as written via leo_send_message to the leo agent)
Why: the owner's answer
Commit:
Veto: n/a (owner)

## D-1141 · 2026-12-03 · B-509: Before the first width measurement, assume side-by-side
Chose: Before the first width measurement, assume side-by-side (the default window is wider than 801 pt, D-1127; it flips on the first real width)
Why: P2 Calm
Commit: 40e2c13b6
Veto: [ ]

## D-1142 · 2026-12-03 · B-509: Fix approach is an agent call
Chose: Fix approach is an agent call
Why: AUTONOMY
Commit: 40e2c13b6
Veto: [ ]

## D-1143 · 2026-12-03 · B-509: Mac only
Chose: Mac only
Why: D-1128
Commit: 40e2c13b6
Veto: [ ]

## D-1144 · 2026-12-03 · B-486: Gate on `#if compiler(>=6.4)` instead of an SDK check; the…
Chose: Gate on `#if compiler(>=6.4)` instead of an SDK check; the private `_webView:` twin stays on both paths
Why: P1 (works across supported macOS versions), consistent with D-897
Commit: 58eca3bfd 3664b5e85 3d2c6034e
Veto: [ ]

## D-1145 · 2026-12-03 · B-486: Platform call: both Mac and iOS; nothing moves to LeoKit…
Chose: Platform call: both Mac and iOS; nothing moves to LeoKit (WebKit glue in each app's own WKUIDelegate class)
Why: Mac/iOS parity rule
Commit: 58eca3bfd 3664b5e85 3d2c6034e
Veto: [ ]

## D-1146 · 2026-12-03 · B-486: Port the shelved net diff, not a cherry-pick of 5711b8431…
Chose: Port the shelved net diff, not a cherry-pick of 5711b8431 alone (the gate is in f19523c5b on top of wip 473e8db84)
Why: owner answer D-1138, implementation approach
Commit: 58eca3bfd 3664b5e85 3d2c6034e
Veto: [ ]

## D-1147 · 2026-12-03 · B-486: Moved doc comments inside the #if branches to satisfy…
Chose: Moved doc comments inside the #if branches to satisfy swiftlint --strict
Why: AUTONOMY implementation approach
Commit: 58eca3bfd 3664b5e85 3d2c6034e
Veto: [ ]

## D-1148 · 2026-12-04 · B-512: Mac only; iOS builds menus per collection-view item
Chose: Mac only; iOS builds menus per collection-view item
Why: D-1130
Commit: 6c18cc2a2 7bee01005 ae72ef87d
Veto: [ ]

## D-1149 · 2026-12-04 · B-512: Tiles, chips and cards claim their own right clicks on…
Chose: Tiles, chips and cards claim their own right clicks on every macOS; <14.4 pops up a hand-built NSMenu
Why: D-1129, P1
Commit: 6c18cc2a2 7bee01005 ae72ef87d
Veto: [ ]

## D-1150 · 2026-12-04 · B-512: One LeoMenuNode description rendered by SwiftUI (list rows…
Chose: One LeoMenuNode description rendered by SwiftUI (list rows + 14.4+ hosted) or NSMenu (<14.4); the old SwiftUI builders are deleted
Why: AUTONOMY (implementation approach)
Commit: 6c18cc2a2 7bee01005 ae72ef87d
Veto: [ ]

## D-1151 · 2026-12-04 · B-512: Template items are now standard Toggles with a checkmark
Chose: Template items are now standard Toggles with a checkmark
Why: P1
Commit: 6c18cc2a2 7bee01005 ae72ef87d
Veto: [ ]

## D-1152 · 2026-12-04 · B-512: Delete… is not red on 13.0–14.3 (no AppKit item API there);…
Chose: Delete… is not red on 13.0–14.3 (no AppKit item API there); 14.4+ keeps role .destructive
Why: P1, accepted gap
Commit: 6c18cc2a2 7bee01005 ae72ef87d
Veto: [ ]
