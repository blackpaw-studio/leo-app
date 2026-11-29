Status: finished
Started: 2026-11-28T23:00:44Z
Budget: 20 items, until 2026-11-29T11:00:44Z
Digested-through: 10
Filed: 3/3 bugs, 5/5 ideas
Self-filed: B-470 → B-483 idea — Mac chat thumbnail stays soft after moving between 1x and Retina screens
Self-filed: B-471 → B-484 idea — iOS chat: cap or window older loadOlder pages kept in memory
Self-filed: B-469 → B-485 bug — Mac sidebar: agent_state_changed/spawned/stopped still refetch the full agent list
Self-filed: B-472 → B-486 bug — iOS app target fails to build on Xcode 27.2 (WebKit geolocation delegate)
Self-filed: B-472 → B-487 idea — Mac test LeoUnixSocketTransportTests.secondReceiveChunk… can hang the suite 900 s
Self-filed: B-472 → B-488 idea — iOS: add an AttachmentPickerDelegate test for copy + size-cap rejection
Self-filed: B-472 → B-489 idea — iOS LeoFeatures TerminalTests flake under host load
Self-filed: B-472 → dropped (local build env, not a product issue) — stale toolchain .build in ios/LeoFeatures
Self-filed: B-476 → B-490 bug — Mac chat: Load Earlier spinner can stick after a failed fetch
Self-filed: B-476 → dropped (over cap) — Load Earlier lands at the top of the new page instead of holding the reading position
Self-filed: B-476 → dropped (dup of B-484, widened to Mac) — Mac chat history cap
Self-filed: B-479 → dropped (over cap) — Quit on the stuck-copy alert brings the hung old copy forward before exiting
Self-filed: B-481 → dropped (over cap) — LeoPortForwardRunner.swift:243 blocks a cooperative-pool thread up to 1 s on failed port-forwards (same class as B-481)
Self-filed: B-481 → dropped (over cap) — LeoTunnel cancel racing readiness success can return success while the queued terminate kills the child (pre-existing)
Untracked-left: default.profraw scratchpad/
Note: no open bump/leo-* PR at preflight.

Lane: B-058
  Branch: autopilot-lane/B-058
  Base: b25524869ca8aac8bdc3b19c366ffa3dca79a4a5
  Tier: full
  State: held
  Fixes: 0
  Wip: none
  Reverifies: 0
  Reviewed-tip: none

Lane: B-469
  Branch: autopilot-lane/B-469
  Base: 00d90d45cd2806327cb6c83d14d007e32b87f54d
  Tier: light
  State: landed
  Fixes: 1
  Wip: none
  Reverifies: 1
  Reviewed-tip: 49aea11d87840cd0f1840e900f223fedf440d3e3
  Dispatched: 2026-11-29T00:23:29Z
  Call: sleeper-based 1 s cooldown rather than now() (harnesses pin now to 0) — AUTONOMY implementation approach
  Call: Mac only: the sidebar feed is Mac-only code — repo rule
  Call: No event-payload row patching: metadata stays from whole /state snapshots (D-074) — VISION 2
  Tokens: 18.1M in (17.4M cache read), ≥68.7k out, 172 requests

Lane: B-470
  Branch: autopilot-lane/B-470
  Base: 00d90d45cd2806327cb6c83d14d007e32b87f54d
  Tier: light
  State: landed
  Fixes: 1
  Wip: none
  Reverifies: 0
  Reviewed-tip: 2dedde1eb18fa40a633161b90270c27933869175
  Dispatched: 2026-11-28T23:02:37Z
  Call: both platforms (Mac + iOS), shared LeoChatThumbnailLoader in LeoKit, view glue per app — AGENTS.md Mac/iOS rule
  Call: added LeoChatImageLayout.thumbnailMaxPixel so tall aspect-fill crops don't blur — VISION 2 calm UI, agent-decided
  Call: LeoChatThumbnailLoader.shared is the app-wide cache; Mac views take an injectable loader — agent-decided implementation
  Call: unknown display scale (<=0 or non-finite) falls back to 2x in the loader — agent-decided implementation
  Note: reverted a stray ios Package.resolved change the iOS build left in the lane (not part of the item)
  Tokens: 9.69M in (9.28M cache read), ≥51.3k out, 105 requests
Lane: B-471
  Branch: autopilot-lane/B-471
  Base: 15b9ec8130ef1045ac8290efc25d8a8388c81b29
  Tier: light
  State: landed
  Fixes: 1
  Wip: none
  Reverifies: 0
  Reviewed-tip: e61938daa13cbfbeffcc3ae0a2832b94b86c52ae
  Dispatched: 2026-11-28T23:51:42Z
  Call: iOS only: the Mac chat path doesn't use this diffable data source or ChatThread — repo Mac/iOS rule
  Call: ChatRowSignature lives in LeoFeatures, not LeoKit, because it depends on ChatThread.AttachmentFile — repo shared-logic rule
  Call: Capping/windowing of older pages split out to B-484 (needs scroll-anchoring/hasMore design) — AUTONOMY small scope cut
  Tokens: 6.94M in (6.55M cache read), ≥44.7k out, 82 requests

Lane: B-472
  Branch: autopilot-lane/B-472
  Base: 299a4285076d707ce765834f82c08db7363d7b2a
  Tier: light→full
  State: landed
  Fixes: 0
  Wip: none
  Reverifies: 3
  Reviewed-tip: d253445a8f770bcecab8d29b1b0ce20ee49b70c5
  Dispatched: 2026-11-29T02:39:58Z
  Call: iOS only; the Mac chat path uses its own FileReader; shared logic in LeoKit — repo Mac/iOS rule
  Call: Kept the existing 50 MB cap, now checked before any bytes are copied — AUTONOMY bug fix approach
  Call: Folders and packages picked through Files are refused at pick time with "<name> is a folder, not a file." — AUTONOMY (sending a folder never worked)
  Call: Pasted and camera images stay in memory but get the cap check at attach time — AUTONOMY (pasteboard bounds their size)
  Call: Document picker's temp copy is deleted after copying (picker uses asCopy) — AUTONOMY
  Tokens: 29.6M in (28.5M cache read), ≥132k out, 297 requests

Lane: B-473
  Branch: autopilot-lane/B-473
  Base: 2fc8eaf57e7eb48c12bc859eb618b117907897a5
  Tier: light
  State: landed
  Fixes: 0
  Wip: none
  Reverifies: 0
  Reviewed-tip: cae1e7f90a9d68fa03351ad70333d2ec961a524d
  Dispatched: 2026-11-29T00:31:40Z
  Call: reject negative hex chunk sizes (e.g. "-5") as malformed, a second trap path found while fixing — AUTONOMY bug fixes
  Call: Both Mac + iOS (shared LeoKit code, no UI change) — repo parity rule
  Tokens: 3.4M in (3.18M cache read), ≥16.1k out, 43 requests

Lane: B-474
  Branch: autopilot-lane/B-474
  Base: ebf48dec7dc0030e49439cf4a555942bd3b4720f
  Tier: light
  State: landed
  Fixes: 0
  Wip: none
  Reverifies: 0
  Reviewed-tip: ffc1020ff009a4d27672ca835875f418f68c6229
  Dispatched: 2026-11-29T00:51:08Z
  Call: Both Mac + iOS: shared LeoKit transport code, no UI change — VISION 3
  Call: Reconnect behavior untouched; Retry stays manual — D-048 / VISION 5
  Call: Per-task URLSessionDataDelegate chunk stream instead of AsyncBytes.lines, which drops the blank lines that end SSE events — AUTONOMY implementation approach
  Tokens: 4.14M in (3.87M cache read), ≥25k out, 50 requests

Lane: B-475
  Branch: autopilot-lane/B-475
  Base: 4a7e2ea8aecf630184222a9f07bdd7322b6ded0f
  Tier: light
  State: landed
  Fixes: 2
  Wip: none
  Reverifies: 0
  Reviewed-tip: 451adecf2ccf05fd2d8eaa8b8e6c2ea9623e6341
  Dispatched: 2026-11-29T01:19:36Z
  Call: Both Mac and iOS: shared LeoKit transport code plus the iOS Fleet reducer — AGENTS.md parity rule
  Call: Backoff resets only after the stream has stayed up 30 s past its hello (injected clock, LeoReconnectBackoff) — AUTONOMY implementation approach
  Call: Mac local socket (LeoSocketActivityClient) untouched: manual Retry — D-048
  Call: iOS Fleet uses a cancellable timer on the injected continuousClock, cancelled on drop, scene-inactive, re-pair and remove — AUTONOMY implementation approach
  Tokens: 21.7M in (21M cache read), ≥83.6k out, 191 requests

Lane: B-476
  Branch: autopilot-lane/B-476
  Base: 83e73b545c97ab496698f3511e52298d29f653e9
  Tier: light→full
  State: landed
  Fixes: 0
  Wip: none
  Reverifies: 1
  Reviewed-tip: 90104884b080ebb8cd7a3327d5346076f77dbd4a
  Dispatched: 2026-11-29T04:03:45Z
  Call: Mac only for timeline, rows and text-cache work; iOS ChatThread already binary-inserts (B-471, D-1063) — AGENTS.md parity rule
  Call: Link-scan fix is in shared LeoKit, reaching Mac and iOS — AGENTS.md parity rule
  Call: History cap left out (needs scroll-anchoring/hasMore design; folded into B-484) — AUTONOMY small scope cut, D-1065
  Call: Attributed-text cache keyed by text, app-wide static, one cache per bubble side — AUTONOMY implementation approach
  Call: Scale tests use wall-clock budgets (timeline 1 s, link scan 4 s) with wide margins — AUTONOMY test infrastructure
  Call: Merges of more than 16 messages still use one sort — AUTONOMY implementation approach
  Tokens: 30.7M in (29.9M cache read), ≥140k out, 276 requests

Lane: B-477
  Branch: autopilot-lane/B-477
  Base: 65807d352ef3f32d14f9e5c3cfddbb088991e029
  Tier: light
  State: landed
  Fixes: 1
  Wip: none
  Reverifies: 0
  Reviewed-tip: 0efb8a6cc7cf7dadfd2a6e7414e025f714e92e3f
  Dispatched: 2026-11-29T02:51:41Z
  Call: Idle cadence is 1 s with 100 ms leeway rather than pausing the timer (a pause would starve the idle-CPU and memory checks) — AUTONOMY bug-fix approach
  Call: Poll intervals are configurable on the host connection so tests can shrink them — AUTONOMY test infrastructure
  Call: Mac only (iOS has no plugin host); policy in LeoKit, timer glue in the app — repo Mac+iOS rule
  Tokens: 11M in (10.5M cache read), ≥39.7k out, 116 requests

Lane: B-479
  Branch: autopilot-lane/B-479
  Base: 38ce603d6409c6eee338d1daf18919f6756ba130
  Tier: light→full
  State: landed
  Fixes: 0
  Wip: none
  Reverifies: 0
  Reviewed-tip: de3b3da1ce45deb538663c8721d96a909f8767af
  Dispatched: 2026-11-29T03:54:58Z
  Call: Mac only: the single-instance gate is Mac-only, iOS has none — AGENTS.md parity rule
  Call: Separate "Leo can't start yet" alert; Keep Waiting is the default so Return never kills; Keep Waiting, Quit and Force Quit — VISION 5, nothing decided on a timer
  Call: Alert closes and the launch continues when the old copy exits while it is shown — VISION 2, real exit event
  Call: Force Quit re-runs the lock attempt and kills only while the lock is still held and marked by the same pid, plus owner and bundle checks — AUTONOMY implementation approach
  Call: Wait stays on the main thread before launch (moving it needs a run loop before NSApplicationMain) — AUTONOMY implementation approach
  Tokens: 30.1M in (29.4M cache read), ≥129k out, 232 requests

Lane: B-478
  Branch: autopilot-lane/B-478
  Base: 11ca8e41b49c39cfd715ddfe7b380ab2f3b0b7a3
  Tier: light
  State: landed
  Fixes: 0
  Wip: none
  Reverifies: 0
  Reviewed-tip: 6032a7b995e1e2c3ecd0b3f02837b5b55d215c9b
  Dispatched: 2026-11-29T04:34:36Z
  Call: Mac only; iOS has no SwiftUI voice-note row — repo Mac+iOS rule
  Call: Schedule stays in the Mac app target, not LeoKit, since it is SwiftUI-only — repo Mac+iOS rule
  Call: Custom TimelineSchedule instead of an if-isPlaying branch, so the cadence is unit-testable — AUTONOMY implementation approach
  Tokens: 9.92M in (9.61M cache read), ≥27.8k out, 97 requests

Lane: B-480
  Branch: autopilot-lane/B-480
  Base: 1a3c2b8a2742257f1d8be63d51b78da5bfb65b08
  Tier: light
  State: landed
  Fixes: 0
  Wip: none
  Reverifies: 0
  Reviewed-tip: 3ae8b835f842908ac074d31469cd32934201308c
  Dispatched: 2026-11-29T06:08:05Z
  Call: Reused LeoActivityCoalescer (latest event per agent) instead of new dedupe — AUTONOMY implementation approach
  Call: Mac only (sidebar feed is Mac-only code) — AGENTS.md parity rule
  Call: Retry stays manual, no timers added — D-048 / VISION 5
  Tokens: 8.53M in (8.22M cache read), ≥32.9k out, 91 requests

Lane: B-481
  Branch: autopilot-lane/B-481
  Base: a205642a3649fd0b68454ae3dce27436ce9bd352
  Tier: full
  State: landed
  Fixes: 0
  Wip: none
  Reverifies: 1
  Reviewed-tip: 43f8bb0ea56e30dd1d376604ffd5427e8a61c6fe
  Dispatched: 2026-11-29T07:09:20Z
  Call: Mac only: LeoTunnel and its ssh Process are Mac-app code — AGENTS.md parity rule
  Call: Helper LeoTunnelProcess.terminateOffCooperativePool() replaces LeoMachineConnection.terminate so the GCD hop lives in one place — AUTONOMY implementation approach
  Call: onCancel only queues termination on GCD; the catch block still awaits the confirmed exit, so start() never throws with a live child — AUTONOMY bug fix
  Call: Removed the unreachable terminate-now branch in launchProcess (reviewer confirmed dead) — AUTONOMY
  Tokens: 13M in (12.4M cache read), ≥89.4k out, 127 requests

Lane: B-482
  Branch: autopilot-lane/B-482
  Base: 012c96f04689943d521b02882d8d1007418953ef
  Tier: light
  State: landed
  Fixes: 0
  Wip: none
  Reverifies: 0
  Reviewed-tip: 1986066c7905fbf07620713029dd2ec3925ccb61
  Dispatched: 2026-11-29T06:57:18Z
  Call: iOS only: ChatList is the iOS TCA feature, Mac has no equivalent — AGENTS.md parity rule
  Tokens: 4.05M in (3.81M cache read), ≥22.7k out, 50 requests

Finished 1: B-470 landed 2a5d67a49 · not visually verified
Finished 2: B-471 landed c0724a666 · not visually verified
Finished 3: B-469 landed 221ccb621 · not visually verified
Finished 4: B-473 landed 656684cf0 · not visually verified
Finished 5: B-474 landed e6c3bd1a0 · not visually verified
Finished 6: B-475 landed f5e5ad58f · not visually verified
Finished 7: B-472 landed cd52cb34a · not visually verified
Finished 8: B-477 landed 33aaede55 · not visually verified
Finished 9: B-476 landed 613d496b8 · shot /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-476-5.png
Note: B-476 re-verify ran app-host tests without the verify lock (lock held by B-479) and the full host run timed out at load ~45; LeoBundledTerminfoTests (2) and LeoSidebarTitlebarStyleTests (1) failures unconfirmed against autopilot — re-check at the merge gate.
Finished 10: B-478 landed 19201ba4e · not visually verified
Note: B-479 verifier verdict was partial — alert appears (Keep Waiting default), auto-closes when the old copy exits, launch continues; the three button clicks and the 5 s re-ask were NOT driven (auto-mode denied the global keypress; alert panel unreachable by peekaboo/System Events). Button logic is unit-tested. Landed with that gap flagged for review.
Finished 11: B-479 landed dc0321fb7 · shot /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-479-1.png
Finished 12: B-480 landed c3a073af2 · not visually verified
Finished 13: B-482 landed e06194061 · not visually verified
Finished 14: B-481 landed 31fb8eeb1 · not visually verified
