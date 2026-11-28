Status: running
Started: 2026-11-28T23:00:44Z
Budget: 20 items, until 2026-11-29T11:00:44Z
Digested-through: 0
Filed: 0/3 bugs, 1/5 ideas
Self-filed: B-470 → B-483 idea — Mac chat thumbnail stays soft after moving between 1x and Retina screens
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
  State: building
  Fixes: 0
  Wip: none
  Reverifies: 0
  Reviewed-tip: none
  Dispatched: 2026-11-28T23:02:37Z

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
  State: building
  Fixes: 0
  Wip: none
  Reverifies: 0
  Reviewed-tip: none
  Dispatched: 2026-11-28T23:51:42Z

Finished 1: B-470 landed 2a5d67a49 · not visually verified
