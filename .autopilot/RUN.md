Status: finished
Started: 2026-12-04T02:17:48Z
Budget: 20 items, until 2026-12-04T14:17:48Z
Digested-through: 0
Filed: 0/3 bugs, 0/5 ideas
Untracked-left: default.profraw scratchpad/
Note: no open bump/leo-* PR at preflight.
Note: preflight inbox applied 3 answers: B-486 retry as re-verify of 5711b8431; B-506 guidance sent to leo agent (done, no code change); B-500 closed as dropped by owner.
Note: promoted B-509, B-512 from ready (next run).
Note: runners B-486 d-68ed67f1b1a8, B-509 d-945ea75fe7d9 (leo implement role).
Note: runner B-512 d-200fcf36c8ad (leo implement role); B-509 dispatches released.
Note: B-486 build runner reported ready (tip 9c67c89f9) but autopilot moved (B-509); re-verify runner d-46ab2f56adca; lane Package.resolved originHash noise reverted.
Note: B-512 build runner reported ready (tip 9d2fa84c7, promoted light→full) but autopilot moved (B-486); re-verify runner d-2ce9c099c58d.
Note: B-506 follow-up — leo PR #366 (ProgressGuidance rewrite + optional done/total on leo_progress; client API unchanged) open, awaiting CI; not merged or released.

Lane: B-058
  Branch: autopilot-lane/B-058
  Base: b25524869ca8aac8bdc3b19c366ffa3dca79a4a5
  Tier: full
  State: held
  Fixes: 0
  Wip: none
  Reverifies: 0
  Reviewed-tip: none

Lane: B-486
  Branch: autopilot-lane/B-486
  Base: 7d7aeb13dd5a94d1748cddef25512d461718cf35
  Tier: full
  State: landed
  Fixes: 0
  Wip: none
  Reverifies: 1
  Reviewed-tip: 6c81445398bce28e3e4c47cc75fa8c8a1f68bf73
  Dispatched: 2026-12-04T03:49:37Z
  Call: Gate on `#if compiler(>=6.4)` instead of an SDK check; the private `_webView:` twin stays on both paths — P1 (works across supported macOS versions), consistent with D-897
  Call: Platform call: both Mac and iOS; nothing moves to LeoKit (WebKit glue in each app's own WKUIDelegate class) — Mac/iOS parity rule
  Call: Port the shelved net diff, not a cherry-pick of 5711b8431 alone (the gate is in f19523c5b on top of wip 473e8db84) — owner answer D-1138, implementation approach
  Call: Moved doc comments inside the #if branches to satisfy swiftlint --strict — AUTONOMY implementation approach
  Tokens: 23.2M in (22.5M cache read), ≥91.2k out, 225 requests

Lane: B-509
  Branch: autopilot-lane/B-509
  Base: 7d7aeb13dd5a94d1748cddef25512d461718cf35
  Tier: light
  State: landed
  Fixes: 0
  Wip: none
  Reverifies: 0
  Reviewed-tip: 375eb7a2548e695a6b13603f9c0f3e81637fc4af
  Dispatched: 2026-12-04T02:19:51Z
  Call: Before the first width measurement, assume side-by-side (the default window is wider than 801 pt, D-1127; it flips on the first real width) — P2 Calm
  Call: Fix approach is an agent call — AUTONOMY
  Call: Mac only — D-1128
  Tokens: 7.23M in (6.94M cache read), ≥25.9k out, 80 requests


Lane: B-512
  Branch: autopilot-lane/B-512
  Base: 9eda67b573d881d458a426e046770c49b03fa7b6
  Tier: light→full
  State: landed
  Fixes: 0
  Wip: none
  Reverifies: 1
  Reviewed-tip: 81ea9f62561dc21e8ac223824d68b5aaab4f7ce6
  Dispatched: 2026-12-04T04:48:37Z
  Call: Mac only; iOS builds menus per collection-view item — D-1130
  Call: Tiles, chips and cards claim their own right clicks on every macOS; <14.4 pops up a hand-built NSMenu — D-1129, P1
  Call: One LeoMenuNode description rendered by SwiftUI (list rows + 14.4+ hosted) or NSMenu (<14.4); the old SwiftUI builders are deleted — AUTONOMY (implementation approach)
  Call: Template items are now standard Toggles with a checkmark — P1
  Call: Delete… is not red on 13.0–14.3 (no AppKit item API there); 14.4+ keeps role .destructive — P1, accepted gap
  Tokens: 23.4M in (22.6M cache read), ≥102k out, 226 requests

Finished 1: B-509 landed 2fc33837a7cb1022c3cc59afb9c85ae279286b34 · not visually verified
Finished 2: B-486 landed b667daa627e45a7bc8503cea3c6ea46a465c4fd6 · shot /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-486-1.png
Finished 3: B-512 landed eb3973d4dd6ebbdcf36a85321b472daea6f9ea1f · shot /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-512-0.png
