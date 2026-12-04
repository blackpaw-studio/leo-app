Status: finished
Started: 2026-12-03T18:12:41Z
Budget: 20 items, until 2026-12-04T06:12:41Z
Digested-through: 10
Filed: 2/3 bugs, 4/5 ideas
Self-filed: B-493 → B-507 idea — External usage plugin shows "$NaN" when session cost is missing
Self-filed: B-494 → B-508 idea — Sidebar row badge still shows leftover attention for stopped agents
Self-filed: B-505 → B-509 bug — Chat layout briefly reports covering at launch (observedContentWidth starts at 0)
Self-filed: B-505 → B-510 idea — Chat still covers the terminal when the terminal column is under 801 pt
Self-filed: B-505 → B-511 idea — Chat image bubble and timestamp clipped at the 320 pt minimum chat width
Self-filed: B-504 → B-512 bug — Tiles right-click opens the first agent's menu on macOS 13.0–14.3
Untracked-left: default.profraw scratchpad/
Note: no open bump/leo-* PR at preflight.
Note: previous run (2026-12-03T00:39Z) died; recovered B-485 (Wip: none) and B-486 (Wip: 473e8db84) as first picks, Tier full.
Note: preflight inbox empty; no ready (next run) items.
Note: runners B-485 d-0696c69e71c0, B-486 d-3113fa356d01 (leo implement role).

Lane: B-058
  Branch: autopilot-lane/B-058
  Base: b25524869ca8aac8bdc3b19c366ffa3dca79a4a5
  Tier: full
  State: held
  Fixes: 0
  Wip: none
  Reverifies: 0
  Reviewed-tip: none

Lane: B-485
  Branch: autopilot-lane/B-485
  Base: 6e155ccf1035151a28529891835ea5b11dd9b83e
  Tier: full
  State: landed
  Fixes: 0
  Wip: none
  Dispatched: 2026-12-03T18:14:15Z
  Reverifies: 0
  Tokens: 16M in (15.5M cache read), ≥84.6k out, 148 requests
  Reviewed-tip: cbf3461d330dc05fdf07419f03fd908309625c03
  Call: Keep the 1 s cooldown measured from the refresh request, same shape as B-469's /state cooldown (D-1066) — AUTONOMY implementation approach
  Call: No change to fetchActivityState: it runs only on recovery, never on the flapping path — AUTONOMY implementation approach
  Call: Mac only: the sidebar feed is Mac-only code; iOS Fleet.swift doesn't have this bug (D-1067) — repo rule
  Call: Red repro in its own test file so the red proof leaves the lane's history untouched — AUTONOMY test infra
  Call: Accepted risk: over a slow link a list fetch longer than 1 s makes event-driven refetches run back to back; at most one in flight, starts ≥1 s apart (same bound as B-469) — VISION 3

Lane: B-486
  Branch: autopilot-lane/B-486
  Base: 6e155ccf1035151a28529891835ea5b11dd9b83e
  Tier: full
  State: shelved
  Fixes: 0
  Wip: 473e8db848c739487eaff9e03455a3ab396b9631
  Dispatched: 2026-12-03T18:14:15Z
  Reverifies: 0
  Reviewed-tip: none
Lane: B-490
  Branch: autopilot-lane/B-490
  Base: fa0b5a3a3f001df3be3d503696c0331d714b607c
  Tier: light
  State: shelved
  Fixes: 0
  Wip: none
  Dispatched: 2026-12-03T19:26:31Z
  Reverifies: 0
  Reviewed-tip: none
  Tokens: 4.68M in (4.51M cache read), ≥20.1k out, 50 requests

Lane: B-492
  Branch: autopilot-lane/B-492
  Base: 519b7e80da83bb16ae6d9b7adcf81953b1bed7a8
  Tier: light
  State: landed
  Fixes: 0
  Wip: none
  Dispatched: 2026-12-03T19:52:57Z
  Reverifies: 0
  Tokens: 7.85M in (7.51M cache read), ≥28.1k out, 86 requests
  Reviewed-tip: 562c446027cfdc9c9b76c4fba52e9866bfdce8eb
  Call: Mac only (iOS chat has its own composer/TCA reducers and already focuses its composer on Reply) — repo Mac/iOS rule
  Call: Window-scoped `replyToChatMessage` environment action, not a model-level focus counter; only the clicked window gets the focus request — AUTONOMY (agent call), VISION 1

Lane: B-493
  Branch: autopilot-lane/B-493
  Base: d33ca809a9556e8d82afefe7cb4fe8ef574c6c7a
  Tier: light
  State: landed
  Fixes: 0
  Wip: none
  Dispatched: 2026-12-03T20:28:39Z
  Reverifies: 0
  Tokens: 6.06M in (5.8M cache read), ≥25.1k out, 72 requests
  Reviewed-tip: e01c77820854ffe63ebacdec99ab1589032f8bc9
  Call: LeoPluginUsageSnapshot.session always sends tokens and omits only costUsd when unreported — VISION 2 (no fake $0; a reported 0 is kept)
  Call: an implausible cost also keeps tokens and drops only the cost — AUTONOMY bug-fix call
  Call: SDK costUsd made optional and Status plugin hides the cost when absent, to avoid "$NaN" — AUTONOMY bug-fix call
  Call: rebuilt and committed the tracked bundle main.js; npm ci from the existing lockfile (no new deps) — AUTONOMY implementation call
  Call: Mac only; the change sits in LeoKit but iOS has no plugin host — AGENTS.md parity rule

Lane: B-494
  Branch: autopilot-lane/B-494
  Base: 10d46cfad44cb2fcb46fe94acb8e0d3c0feec960
  Tier: light
  State: landed
  Fixes: 0
  Wip: none
  Dispatched: 2026-12-03T20:59:33Z
  Reverifies: 0
  Tokens: 12.3M in (12M cache read), ≥37k out, 123 requests
  Reviewed-tip: 3b7af2a1cdead000d2ff09ae409d74d639de517d
  Call: Skip stopped agents in the Dock count (`overlayingAttention`) rather than letting any action clear it — VISION 2 (no badge for a state the user can't act on); consistent with D-1051/D-1052
  Call: Mac only — iOS sets no app-icon badge; its Chats tab badge comes from the inbox, which already drops stopped agents (D-1052) — repo Mac/iOS rule
  Call: Left the sidebar row badge for stopped agents alone — out of scope

Lane: B-497
  Branch: autopilot-lane/B-497
  Base: 1b97f2e9cda6016f587e5941f470f9293090c3ad
  Tier: light
  State: landed
  Fixes: 0
  Wip: none
  Dispatched: 2026-12-03T21:59:44Z
  Reverifies: 1
  Tokens: 15.2M in (14.6M cache read), ≥55.6k out, 165 requests
  Reviewed-tip: f9752e3b9bcacfcda945f9a0919b42c97d7df77a
  Call: Installed but signed-out agent anchors the setup plan, ranked below signed-in; only "none installed" blocks Continue — VISION 2 (no invented state)
  Call: Copy-only UI change (step text says sign-in can wait); per-row "Sign in…" kept — stop list (no feature removed)
  Call: Platform = Mac only, because iOS has no setup/onboarding flow; logic lives in LeoKit — AGENTS.md parity rule

Lane: B-500
  Branch: autopilot-lane/B-500
  Base: e0d2210a44d4102115f72101d6c15c67110658fd
  Tier: light
  State: shelved
  Fixes: 0
  Wip: none
  Dispatched: 2026-12-03T21:41:29Z
  Reverifies: 0
  Reviewed-tip: none
  Tokens: 1.13M in (1.03M cache read), ≥6.89k out, 15 requests

Lane: B-504
  Branch: autopilot-lane/B-504
  Base: 16faf6f8d7b0f1a5a2342b439903486779e8dbc0
  Tier: light
  State: landed
  Fixes: 0
  Wip: none
  Dispatched: 2026-12-03T21:43:20Z
  Reverifies: 0
  Reviewed-tip: d7fbf425bf1bf6ea641c0c441f253ac5a84bbb85
  Tokens: 35M in (34.4M cache read), ≥95.4k out, 257 requests
  Call: Grid tiles, chips and cards claim their own secondary clicks via a new `LeoSecondaryClickMenu` (`NSHostingMenu`, macOS 14.4+); list rows keep `.contextMenu` — bug-fix implementation approach, AUTONOMY
  Call: Mac only: iOS builds its tile, chip and card menus per `UICollectionView` item, so it has no shared-list-row bug (confirmed from code, not on a device); nothing to put in LeoKit — Mac/iOS parity rule

Lane: B-505
  Branch: autopilot-lane/B-505
  Base: 5bb9c5a6ff2f23cd6fe4b825caa5f2f211ab2a68
  Tier: light
  State: landed
  Fixes: 0
  Wip: none
  Dispatched: 2026-12-03T22:15:23Z
  Reverifies: 0
  Tokens: 10.5M in (10.2M cache read), ≥33.6k out, 113 requests
  Reviewed-tip: cc38753b854cc9273011fe43a286ecb25374721d
  Call: Replace the hard-coded 1000 pt side-by-side threshold with 480+1+320 = 801 and keep chat covering below that; reverses d62879ff6's replace-below-1000 behaviour, as the report asks — AUTONOMY (bug-fix approach is an agent call)
  Call: Mac only; iOS has no side-by-side chat — Mac/iOS parity rule

Lane: B-506
  Branch: autopilot-lane/B-506
  Base: b70702dbb78134fe32e2c4ff403e19152311420c
  Tier: light
  State: shelved
  Fixes: 0
  Wip: none
  Dispatched: 2026-12-03T23:03:05Z
  Reverifies: 0
  Reviewed-tip: none
  Tokens: 1.26M in (1.14M cache read), ≥8.15k out, 16 requests

Lane: B-496
  Branch: autopilot-lane/B-496
  Base: a62c6652f88aa9d6f866a9906a803035116af13f
  Tier: full
  State: landed
  Fixes: 0
  Wip: none
  Dispatched: 2026-12-04T00:30:00Z
  Reverifies: 1
  Reviewed-tip: 3ee0d1c5b3a27be9dd381002b6bf0c4b47a7a179
  Tokens: 46.4M in (45M cache read), ≥191k out, 344 requests
  Call: Both Mac and iOS: shared LeoControlWire, availability, copy and denial check in LeoKit; Mac only swaps to the shared types, iOS gets the new UI — AGENTS.md parity rule
  Call: iOS shows inline feedback for all four control verbs; start, stop and restart keep their alerts — AUTONOMY: implementation approach
  Call: Compact runs without a confirmation, as on Mac; Clear is behind a confirmation; iOS Interrupt keeps its existing confirmation — AUTONOMY: implementation approach
  Call: A denied token is held per agent screen and cleared only by a manual Retry — VISION 2
  Call: The prompt box is its own section at the top of agent detail: one line, with Send and Return to send — VISION 4
  Call: The prompt box shows for any agent on the daemon but is disabled unless the agent is running — VISION 2
  Call: Interrupt is not gated on `agent_control`, so it stays on iOS as before — nothing removed

Finished 1: B-485 landed 601f8c9018650f83bc23cf303bffb6181841eb03 · not visually verified
Finished 2: B-490 blocked
Finished 3: B-492 landed 3d6e67e24ab62ee4a6c10a3e32a4ff9b7f07404e · not visually verified
Finished 4: B-493 landed f632dfedf0479d00700e16763de872dcb4766e66 · not visually verified
Note: B-486 runner d-3113fa356d01 cancelled at 3h (21:14Z) while integrated and in review/verify; its nested subagents may still be running in the shelved branch's former lane.
Finished 5: B-486 blocked
Finished 6: B-494 landed 389c767d66d437cfa7c21ecb9fd3911d222ef768 · not visually verified
Finished 7: B-500 blocked
Finished 8: B-497 landed 2011513a7fa5d705f540ca1293b889d54e9514dd · shot /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-497-1.png
Note: B-497 verifier reports one --foreground click may have landed in Paint (studio.blackpaw.paint) while it was frontmost; unchecked.
Note: Mac test theLiveAppMenuItemsSayLeo failed in B-494/B-497 verifier runs (extra "Quit and Keep Windows" menu item); passed on the re-verify full suite.
Finished 9: B-505 landed 4cd1a0f53ec3285110f748bb66865f217173c3e9 · shot /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-505-2.png
Finished 10: B-506 blocked
Finished 11: B-504 landed 5091b6a4e · shot /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-504-2.png
Finished 12: B-496 landed 746f61e7c · shot /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-496-1.png
