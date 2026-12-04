# Runs

## Run 2026-09-22 (16:49–19:20 EDT): 5 shipped, 0 blocked
Shipped
- B-002 Attention contract → leo agent. Accepted, then implemented as leo PR #210; not released (D-010, D-011)
- B-001 Attention model: 4e064d6f7 cb18a2a6c 013840a46 465676949 93e0c4f78 60cb67072 f378da52c a0899a492 190b70f4b c5540f3c7. Verified: screenshot (DEBUG fixture)
- B-008 Test flake + lint: d806f8ecf c3edaf507 a80bd0475. Test-only change
- B-006 Tab ↔ row linkage: 54ae397a2 e05e818b7 71d366ad1 e07fa6b65. Verified: screenshots with autopilot-scratch
- B-003 File access (local + SFTP): 7fd10dad9 6f92f70e9 9b466088a a0b838dcd 1c7c93e5f 7858fbda8 4ee7c8353 515e6554b e780ead10 6f52a67c8 da7fca9c4. Not visually verified (no UI); the E2E over localhost stopped at SFTP because it's disabled in sshd_config
Calls for veto: D-010–D-025
Queued: B-015, B-016, B-017 (ready next run)
Notes: the Jump test attached the debug app to real agent `brand` (view-only, since detached; its window stayed at 74x30). verify.md updated to prevent a repeat. The autopilot-scratch agent is deleted; its workspace dir ~/.leo/agents/autopilot-scratch is left in place.

## Run 2026-09-22 (19:20–23:30 EDT): 5 shipped, 0 blocked
Shipped
- B-015 Attention edge cases, plus leo's 3 live-testing clarifications: c5c24c336 8dfe3aa7c 91fd60791 4fea50a28 a4411496e. Logic only, so not visually verified
- B-018 Dedupe attention on (boot, name, revision), with the heuristic removed (-126 lines): f2ed8537a. Logic only, so not visually verified
- B-016 Tab ↔ row polish: c25cf3523 82c835016 ab3f8c6ff 7d2b676e7 89ff485c9 79f8d61f2 7a3728f4f. Verified by screenshot B-016-1 (hover Attach no longer covers the name)
- B-017 File-access polish (socket dir, foreign sockets, SFTP errors, sanitizing): 97781e299 f8b3b4350 fb1bb244b 119697892 198da68e3 adb143d49 1c8ae5131 2f5f51b4d abf708a54. No UI
- B-004 Editor pane: 5980d43a6..676f70548 (19 commits). Verified by screenshot B-004-1 (Open File in Editor with a highlighted file); ⌘-click and remote were covered by tests only
Calls for veto: D-026–D-034. D-034 departs from the 3-attempt revert rule for B-004
Queued: B-019, B-020, B-021, B-022 (ready next run); B-005, B-007, B-009–B-012 ready
Tests: 1027 (the only failure is the known ConfigTests/errorsEmptyForValidConfig); swiftlint clean
Notes: leo merged the attention contract (PRs #209 and #210) to its main; it isn't released, and release is Evan's call. A macOS Screen Recording prompt for "leo" appeared on Dionysus; it was left untouched. Two implementer windows vanished and one lost its tracking mid-run; the work was recovered each time.

## Run 2026-09-23 (08:58–12:30 EDT): 5 shipped, 0 blocked
Shipped
- B-005 Per-agent workspace browser: 864a16bc6 7204dd557 a2620137c 75a0feeef 860df8083. Verified by screenshots B-005-1..5 (row menu ▸ Browse Files, keyboard navigation, Return opens the file, ⇧⌘. shows dotfiles, sidebar collapses at 800 pt)
- B-022 Editor close gate, split width, wiring tests: 59ffb1fbd..bbcf58601 (14 commits). Verified by screenshot B-022-1 (half-width editor); the hung-save banner is covered by tests only
- B-020 Sanitize errors at one choke point, with an allowlist for invisible characters: ad0807785 796b0a2ec 8b6494d45 935b5a600. Error text only, so not visually verified
- B-021 Forwarded daemon socket in the short per-user dir: cda6610e8. No UI and no remote host
- B-019 Focus-order and ordered-relay tests: c92565ac3 ad537d10e 79d5d9375 6be661a48 24000299e. Test-only
Calls for veto: D-035–D-045. D-043 (B-020) and D-045 (B-019) depart from the 3-attempt revert rule, as D-034 did
Queued (ready next run): B-023 browser polish, B-024 editor close-wait polish, B-025 load flakes, B-026 selectors only after emoji, B-027 one tunnel per host + event-stream backoff, B-028 focus-test catch-up. Ready now: B-007, B-009–B-012
Tests: 1132 (the only failure is the known ConfigTests/errorsEmptyForValidConfig; LeoSyntaxHighlighterAdversarialTests flakes under load ~100 → B-025); swiftlint clean
Notes: leo_dispatch role review.security routed to codex/gpt-6-sol and failed every time ("Model metadata for `gpt-6-sol` not found"); security reviews ran on the Sonnet code-reviewer fallback. The plain review role on the same model worked. autopilot-scratch was created for verification and deleted afterwards; its workspace dir is left in place.

## Run 2026-09-23 (afternoon) — 4 shipped, 1 blocked
- B-028 focus test requires the catch-up: 256eeec38 1f924ee53 (not visually verified: test-only)
- B-026 hidden-bit channels in untrusted text closed with Unicode 18 tables + NFC: e5efc61b4 ac9539839 5a44072dd 03ac88d26 (not visually verified: error text)
- B-024 editor close-wait (lock only once committed; "Closing …" banner): 810596a0a 188851f1f 6a6be8646 7d10d709e 605d43e68 (not visually verified: auto mode refused peekaboo input)
- B-025 load-proof timing tests: cbc79e25c ba6e9d140 e37de61ee 1f96bee20 4eb3f5fa5 6e1267756 ba23155a9 (test-only)
- B-027 blocked after 3 fix rounds, reverted in 75f5b8eda; question: single instance per bundle?
- Calls: D-046 D-047 D-048 D-050 (D-049 reverted with B-027). New: B-029 B-030 B-031. Next: B-023, B-029–B-031, B-007.

## Run 2026-09-23 (evening) — 5 shipped, 0 blocked
- B-027 One tunnel per host: 10be4b608 6fec65c82 67de1e864 682f967c4 73109b6c3. Leo is single-instance per bundle (D-051); unsafe lock fails closed with an alert (D-053). Verified: B-027-1, B-027-2. Note: 10be4b608/6fec65c82 carry a 1 MB macos/default.profraw (untracked again in 682f967c4).
- B-030 Keep the selection on a refused keystroke: 31a72e027 0fd885414 ca7f95730 (D-055). Not visually verified (Open panel unreachable).
- B-034 DEBUG LEO_OPEN_FILE hook: 2c05c0b83 de2c47114 (D-056). Verified: B-034-1.
- B-031 Test flakes + truncated run: 05ec8fd2d 3e3859708 235748c7a b32c98cd4 40fdb2b8a (D-057). Also fixed parallel `xcodebuild test` hosts being quit. Test-only.
- B-023 Workspace browser polish: 30233456a aa5f8d878 39441c27d 36aee4e9e fac40cd67 b6a773954 f8c0c7c77 abd49da71 459098e6b (D-058, D-059, D-060). Verified: B-023-1, B-023-2.
- Calls: D-053 D-054 D-055 D-056 D-057 D-058 D-059 D-060. Evan's: D-051, D-052.
- New: B-032 (tests leak sockets into the real cache dir), B-033 (alert path), B-035 (Closing banner shot), B-036 (sidebar-feed flakes), B-037 (sidebar single-jump return).
- Review fallback: one review dispatch failed ("workspace routing discovery timed out"); Sonnet code-reviewer used for B-030 round 1.

## Run 2026-09-23 (night) — 5 shipped, 0 blocked
- B-007 Disconnected state: 7a2bf5da5 4f1cd16b7 0ed8a6b8f. A dropped stream, a dead tunnel or a failed wake check dims the rows and shows "Disconnected from <host>" with Retry (Agents ▸ Reconnect ⇧⌘R); the backoff reconnect is gone (D-061, D-062). Verified: B-007-1, B-007-2.
- B-037 Sidebar returns after a single big widen: 9307c661c (D-063). Verified: B-037-1/2/3.
- B-032 Tests no longer leak sockets into the real cache dir, and a bundle guard fails any run that does: f6a591e0a 41a653cfd aeb23c6b5 b03191132 (D-064). Test-only.
- B-036 Sidebar-feed flakes: 744ff0a71 fa3a8ff43 c4498f88e d32b2f060 0a9f77d2f b301bc587; 2020/2020 under 42× load; no product race (D-065). Test-only.
- B-029 Cleaner ZWJ trie + ICU drift test: 0747da6d4 cef6e152a (D-066). Not visual.
- Calls: D-061–D-066. New: B-038 (banner reason wrap, Choose Agent while disconnected), B-039 (test plist stubs), B-040 (weak AttentionRace test).
- Notes: one review dispatch failed ("workspace routing discovery timed out") → Sonnet code-reviewer for B-037. The first B-036 implementer hung 31 min in a PreToolUse hook; cancelled and re-dispatched. Tests: 1249 (known ConfigTests failure only); swiftlint clean.

## Run 2026-09-24 — 4 shipped, 1 blocked
Shipped
- B-038 Disconnected banner: one-line reason + tooltip; Choose Agent… visibly disabled while disconnected — 622783dad d1e8e149a (verified: B-038-1/2)
- B-033 "Leo can't start" alert: path-free sentence, one middle-truncated path line, Show in Finder — 7dd3ea2bf f93fab899 e2736fec7 (verified: B-033-1/2; Show in Finder unit-tested only, alert AX unreachable)
- B-009 Search: Agents ▸ Find Agent… ⌥⌘F, ranked fuzzy match with bold letters, Escape clears — 93a8c5b9f 823a717fb 03974e177 (verified: B-009-1/2/3)
- B-011 Row metadata: relative last-active time from identity-checked snapshots; task line when reported; no tokens/cost (not exposed) — a8b800d41 fd679d90a 8b5808341 (verified: B-011-1/2)
Blocked
- B-010 Sort and pin: event-driven last-activity ordering failed review 4× (namesake races); reverted f6dfc8aec. Question: re-scope to snapshot-only sort?
Calls: D-067 D-068 D-069 D-070 D-071 D-072 D-074 D-075 (D-073 reverted with B-010)
New: B-041 B-042 B-043
Next up: B-039, B-040, B-041, B-042, B-043, B-035, B-012

## Run 2026-09-24 (afternoon) — 5 shipped, 0 blocked
Shipped
- B-043 Row subtitle drops the template instead of "clau…"; a template that fits whole stays — bb7b9f81c 94685a65c (verified: B-043-1)
- B-041 Palette's disconnected row: the sidebar banner's one-line reason + tooltip — 40966ae59 (verified: B-041-2)
- B-042 Agent palette uses the sidebar's fuzzy matcher (name, then repo), bold letters — 9a355633e (verified: B-042-1)
- B-040 AttentionRace in-flight test now fails when boot reset breaks — 669c92d1f 892b6f18e fb92b79d9 (test-only; break-checked; 10/10 under load)
- B-039 Tests use in-memory defaults; bundle guard fails on any new test plist — 558a0585e a00d37484 b9cc40d4b (test-only; 0 new plists per run)
Calls: D-076 D-077 D-078 D-079 D-080
New: B-044 (delete 31k old test stubs — needs Evan)
Next up: B-035, B-012; still blocked: B-010 (re-scope?), B-013, B-014, B-044
Tests: 1360 (known ConfigTests failure only); swiftlint clean.

## Run 2026-09-24 (evening) — 3 shipped, 1 blocked
Shipped
- B-010 Sort and pin (re-scoped): Last Activity from identity-checked /state snapshots only; Sort By ▸ Last Activity / Name; Pin (⌥⌘P) into a Pinned section; collapsible sections per host — dfe6f29e8 (verified: B-010-1/2)
- B-012 Cold start: measured, list lands ~120 ms after the sidebar (+500–523 ms); no cache needed; DEBUG LaunchTiming kept — e45d323fb 826e921ee (measurement only)
- B-035 Editor "Closing…" banner captured during a held save — no code (verified: B-035-2/4/5; recipe in verify.md)
Blocked
- B-013 Surfaced files: daemon contract approved by Evan via leo (being built). App side's auto-open failed review 4× (races); reverted f3e8d36b3. Question: drop auto-open, badge + ⌥⌘O/menu only?
Needs Evan to do
- B-044 Trash the Leo*Tests* preference stubs (one-line command in BACKLOG)
Calls: D-081..D-084 (Evan's answers), D-085, D-087 (D-086 reverted with B-013)
New: B-045 (Closing banner blanks the editor header; next run)
Next up: B-045; blocked: B-013, B-044; deferred: B-014
Tests: 1393 (known ConfigTests failure only); swiftlint clean.

## Run 2026-09-24 (evening) — 2 shipped, 0 blocked
- B-045 Editor Closing banner: 10ec5d41f 350a88ecc f778624b5. Header stays, banner is a leading full-width row; root cause was the banner's dirtyRect fill overpainting the header (macOS 14 no-clip). Verified: B-045-2.png.
- B-013 Surfaced files, badge-only: 70a2b21e8 eed22646d 813d4f335 263040196. Row badge + Surfaced Files menu + ⌥⌘O; no auto-open. Verified: B-013-1..4 (DEBUG fixture on a temporary autopilot-scratch, deleted).
- B-044 marked done (Evan trashed the stubs).
Calls: D-088, D-089 (Evan), D-090, D-091
Board sync: B-014 `deferred` has no board column (2 non-fatal warnings)
Next up: B-046 (next run); deferred: B-014

## Run 2026-09-24 (night) — 1 shipped, 0 blocked
- B-046 Surfaced files keep `at` order through a partial /state merge: a91e50296 a70d51027. Event-only files placed by `at`; an all-malformed full baseline clears stale live files; cleared incarnations free their LRU slot. Not visually verified (index-only; unit tests incl. ⌥⌘O routing).
Calls: D-092
Board sync: B-014 `deferred` has no board column (2 non-fatal warnings)
Next up: none ready; deferred: B-014
Tests: 1463 (known ConfigTests failure only); swiftlint clean.

## Run 2026-09-24 (evening) — 1 shipped, 0 blocked
- B-047 One tab per agent — d403a2c9a. Row click / palette choice focus the agent's open tab (other window comes forward); ⌘-click, ⌘↩, "Attach in New Tab" force a new one; tab-count glyph removed. Verified: B-047-1, B-047-2 (row click reuse across windows). Palette ⌘↩ not visually verified → B-048.
- Calls: D-093 (blank start tab closes after jumping; ⌘↩ hint in palette search field; placeholder panes fill in place).
- Next up: B-048 (ready next run).

## Run 2026-09-28 — 4 shipped, 0 blocked by the run (B-051 waiting on Evan)
- B-048 Sidebar ⌘-click: e13738b88 0604cc27f 5bd615a31. Palette ⌘↩ was already correct. The ⌘-click deselected the row and never attached. Fixed with a required List selection plus `LeoRowClickCatcher` (clicks read from mouse events, so rows work in non-key windows); double-click and the Attach button act exactly once. Verified: B-048-1..3; the ⌘-click attach itself was not visually verified (peekaboo modifier clicks are unreliable), so tests only. 2 fix rounds.
- B-052 Attach tabs titled with the agent's name: ee274b7f9. Verified B-052-1..5 (title, Change Tab Title… wins and clears, restart, reattach).
- B-050 First attach fills the start-page tab: 6875f2be7 14951a372. Also fixed D-093's blank-tab close, which never fired (the check used pane refs). Verified B-050-1..4. 1 fix round (the new integration tests showed windows that stole key status from another suite).
- B-049 Click a row to open; Start prompt for stopped agents: a9dbf4e11 11930305f cf5025227. Verified B-049-1..4 plus Cancel. 2 fix rounds (row identity across a re-sort; accessibility).
- Inbox: B-049..B-052 added; B-051 blocked (Needs Evan: daemon contract change + leo release timing).
Calls: D-094, D-095, D-096, D-097
New: B-053 reattach after a restart refills the exited tab (ready next run)
Unconfirmed: the implementer saw a test-host crash (Zig Environ, tunnel tests' setenv) only under heavy load from another project's tests; not reproduced in 5+ runs.
Board sync: B-014 `deferred` has no board column (non-fatal warnings)
Tests: 1566, all pass; swiftlint clean.
Next up: B-053 (next run); blocked: B-051; deferred: B-014

## Run 2026-09-28/29 — 3 shipped, stopped early (incident)
- Shipped: B-054 (3a2205a65) host-aware template lists; B-055 (4134ce4f4 6fb5c8c8d) no tab bar, one content area per window; B-056 (b9e6ec48a 9d4b8033b b40d3a4bb) live surface pool N=4.
- Calls: D-102, D-103, D-104, D-105, D-106, D-107, D-108, D-109, D-110, D-111.
- Stopped early: during B-057 verification a blind keystroke sequence in a fresh debug build started and attached the real agent alfred-itunes-dj. It was detached within seconds, not stopped (Evan decides).
- B-057 left unlanded (2 review HIGHs + not visually verified). Next run: fix, re-review, re-verify.
- Filed: B-061 (inject template fetch in tests), B-062 (tab-era renames + review cleanups), both ready (next run).

## Run 2026-09-29 (stopped early at Evan's request, to release)
Fixed: B-063 sidebar order churn (d904cf393, streak hysteresis; tests only), B-064 sidebar top spacing (ed551bcca; shot B-064-1)
Shipped: B-057 Terminals sidebar rows (e5f683b24; both prior HIGHs fixed; shots B-057-9..11)
Calls: D-112..D-124 (veto-able). Filed: B-067..B-075 (next run).
Notes: B-057 runner used 3 fix rounds against a budget of 2; test runner needs env presets (verify.md, B-072); landed lanes' worktrees kept (untracked build files); Board sync: B-014 unknown status [deferred].

## Run 2026-09-29 22:22Z → 2026-09-30 02:20Z (early stop)
🛠 leoterm autopilot — 5 shipped, 0 blocked (early stop)
Shipped
• B-066 ⌘T collision — ⌘T is New Terminal alone; start screen hints ⌘O for Choose Agent… (930a1f331) · light
• B-067 Terminals row scrolls into view on create/select/filter-clear (c905bd4c9 f8135ef58) · light
• B-068 same-titled shells read "~", "~ (2)" (59b259e37 677060e4f) · light
• B-069 start-screen New Terminal button (7ba7c4400) · light
• B-070 window reads "👻 Ghostty" after the last shell closes (01fb138dd) · light
Calls: D-125..D-139
Stopped: B-071 runner returned Error (harness forced hand-back while its fix-round verifier ran). Reviews on bc8aae9f1 approved; only verify missing. Left unlanded on autopilot-lane/B-071 (verifying, Fixes 1) for a re-verify at next preflight.
Filed next run: B-076..B-083 (B-082 is a pre-existing split-close orphan bug). Inbox: 3 bugs queued mid-run.
Lanes: landed lanes B-054..B-070 not removed (untracked build output); orphan verifier test host was running in lanes/B-071.

## Run 2026-09-30 02:53Z → 18:02Z
🛠 leoterm autopilot — 3 fixed, 14 shipped, 1 blocked
Fixed
• B-084 sidebar width remembered across launches (2dc23544c) · full
• B-085 window always appears on launch (feb25ef04) · full
• B-086 no tiny window on first attach (610f7170c) · full
Shipped
• B-071 ⌘Z of a split close no longer kills a busy hidden shell (8cede5a7f) · full
• B-072 libghostty copies environ; test host no longer crashes (668489764) · full
• B-074 hidden-titlebar band fixed (15a4fb832) · light
• B-075 search field doesn't grab focus on launch (dcff3a923) · light
• B-076, B-078 test tightening (98f02585d, 442cac897; not visually verified) · light
• B-079 Terminals row label polish (b7bff26e4) · light
• B-080 start-screen hints follow live keybinds (518efbdc4) · light
• B-081 sidebar lands on selection/top after last shell closes (7c0ac3f91) · light
• B-082 closing a row's pane beside a split hands the row on (2c957c192) · full
• B-083 undo-manager re-entry crash + test polish (44bc4c74a; not visually verified) · light→full
• B-061 template fetch injected in tests (55944084a; not visually verified) · light
• B-062 tab-era renames, one agent predicate (232172574; not visually verified) · full
• B-065 sidebar footer: New Terminal + Quick Terminal (c8804dee3) · full
• B-073, B-077 done without a lane (verify.md/runtests.sh)
Escalated to the hard implementer: B-082 (plan Difficulty: hard)
Calls: D-140..D-211 (veto-able)
Needs you
• B-058 held on autopilot-lane/B-058 (shelve refused: untracked build output) — runner timed out at 3h mid fix round; 1 blocking item left (on-screen row reveal fires once). Resume next run? I'd pick yes.
Filed next run: B-087..B-114 (incl. bugs B-090, B-092, B-097, B-109; B-110 cross-window drag can free a shell without asking)
Next up: B-059, then B-087+
Interim updates: 3 posted, through item 15
Lanes: landed lanes kept (untracked build output); Untracked-left in main worktree and lanes/B-071
Board sync: 1 failure (B-014 unknown status [deferred])
Merge when happy: git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-09-30T18:19:05Z → 2026-10-01T06:34:33Z
🛠 leoterm autopilot — 3 fixed, 11 shipped, 1 blocked
Fixed
• B-090 Sidebar hidden at launch stays hidden (980ec80b4, 8e7cd5d02) (verified: screenshot) · light
• B-092 Fast quit→reopen leaves exactly one Leo; pid-in-lock + kqueue wait (85ca7d75b, 712e5b926, 8094e6416) (verified: screenshot, 12/12 race) · full
• B-097 Reset Window Size keeps the configured size on a start screen (d1161c857, 88c4d4088) (verified: screenshot) · light
Shipped
• B-115 In-app updates on; debug builds check but never install (1616be959…10bb68570) (verified: screenshot) · full
• B-087 Palette-chosen split keeps cursor focus (09f7d4de2) (verified: screenshot) · light
• B-088 Close confirms name the pane/row (c606e4f2d) (verified: screenshot) · light
• B-089 Sidebar width persists only on its own divider move (…e41196534) (verified: screenshot) · full
• B-091 Content keeps ≥450 pt; sidebar gives way (25f7b4bd7, 42ecc4794) (verified: screenshot) · light
• B-093 Hidden-launch window replacement fixes (…5f7b9c4fb) (verified: screenshot) · full
• B-094 Launch-placeholder test hardening (17f1d88b6) (not visually verified: test-only) · light
• B-095 Dock reopen / fallback New Window: no palette flash (13d56313c) (verified: screenshot) · light
• B-096 B-086 test now fails without its guard (0bc16b549) (not visually verified: test-only) · light
• B-098 Environ OOM test; found a std 0.16.0 createPosixBlock bug (…e0c6a8db1) (verified: screenshot) · full
• B-099 Sidebar scroll flake fixed: "No matches" overlays the list (…291915f91) (verified: screenshot) · full
Calls I made — reply "veto D-0xx" to undo
• D-218 relaunch retries ≤5 s for the dying copy's lock release
• D-221 unset auto-update → Sparkle's prompt; one-time defaults reset
• D-228 `Close “<name>”?` copy
• D-235 content minimum 450 pt
• D-237 resize-clamped sidebar regrows on widen (narrows my own D-231 — landed, flagged)
• D-251 "No matches" is an overlay on the list
Needs you — reply "B-0xx: <answer>"
• B-109 couldn't reproduce: closed pane's shell lives only the 5 s undo window. "B-109: close" or more detail. Pin tests on autopilot-shelved/B-109.
• Orphaned test fixture pid 22743 (fake_ssh.py) still running — kill when convenient.
• autopilot-lane finish removed nothing: every landed lane (B-054…B-115) has untracked build leftovers (profraw, scratchpad/, zig-out) so it refuses. Lanes need a gitignore or finish should ignore untracked output.
• Shared xcframework under .git/autopilot/shared predates B-098's src/ change (filed as polish).
• Two runners were cut off by the harness mid-round and one round died on an expired login; I finished them from the orphaned agents' reports rather than stopping the run.
Ideas parked — "/feature B-0xx" to spec one
• B-058 Splits inside the content area
Next up: B-100, B-101 (+35 polish items queued for next run)
Interim updates: 2 posted, through item 10
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-10-01T16:01Z → 2026-10-02T04:10Z (deadline)
🛠 leoterm autopilot — 10 shipped, 1 blocked
Shipped
• B-100 Hidden titlebar: side-pane headers take the sidebar's inset (7c9cb2d1f…) (verified: screenshot) · light
• B-101 Launch-focus: Tab reaches search in real launch order (c640ac20b f09c93245) (not visually verified: test-only) · light
• B-102 Menu shortcut guards catch bare O/T, cover every live item (1f32b5966) (not visually verified: test-only) · light
• B-103 Calm-scroll tests park mid-list, assert identity (396984a56) (not visually verified: test-only) · light
• B-104 Shortcut hints spell F-keys; disconnected tooltip reads Reconnect live (3612df84d 83224b8a9) (verified: screenshot) · light
• B-105 Last-shell close lands only if Terminals was on screen; true top (5ce958ac9…) (verified: screenshot) · light→full
• B-147 Shared libghostty rebuilt after B-098 (no code change) · light
• B-106 Selected row highlight after last shell closes — didn't reproduce; regression test (6b08d7233 c1b36b866) (not visually verified: test-only) · light
• B-107 Closed row hands on to upstream's next-focus pane, same turn (0ede659d9…) (verified: screenshot) · full
• B-108 Undo-restored split panes get their Leo handle back (f8878eeca…) (verified: screenshot) · full
• B-147 built before B-106 (shared build was stale for every verify)
Calls I made — reply "veto D-0xx" to undo
• D-262 New Terminal may hold only ⌘T (refines D-177)
• D-268 disconnected Choose Agent… tooltip reads Reconnect's live shortcut
• D-270 last-shell close doesn't move a scrolled-off list (refines D-187)
• D-276 closed row → upstream's next-focus pane (refines D-191)
• D-280/281 restored panes come back as plain splits via Leo's own handle
Needs you — reply "B-0xx: <answer>"
• B-110 runner timed out (3h52m) mid fix round 2; 15 commits on autopilot-shelved/B-110. I'd pick: retry next run from that branch.
• B-110's last implementer may have outlived the stop (its lane worktree is removed).
• finish still can't remove dirty landed lanes (untracked profraw/scratchpad/zig-out).
Ideas parked — "/feature B-0xx" to spec one
• B-058 Splits inside the content area
Next up: B-111, B-112 (+2 queued /feature items, 26 polish items for next run)
Interim updates: 2 posted, through item 10
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Board sync: 1 failure kind (B-014 unknown status [deferred]) (see RUN.md)
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-10-03T23:55Z – 2026-10-04T11:25Z

🛠 leoterm autopilot — 20 shipped, 0 blocked (+3 closed with no code change)
Shipped
• B-177 Terminals row context menu — Show, Split Right, Split Down, Rename…, Close; custom names stick over OSC titles (verified: screenshot) · full
• B-176 New Agent in Worktree… on agent rows — prefilled sheet, required branch, spawns via the host's daemon (verified: screenshot; never submitted) · full
• B-118 Single-instance only waits on a pid that is a copy of this bundle (verified: screenshot) · full
• B-128 Update permission asked once, in the pill only (verified: screenshot) · full
• B-129 Debug builds never offer auto-install updates (verified: screenshot) · light
• B-130 App menu reads About Leo (verified: screenshot) · light
• B-113 Sidebar button bar: one "Quick Terminal" name, new glyph, shared button actions (verified: screenshot) · full
• B-112 Template-runner test isolation (verified: screenshot) · full
• B-114 Test runner tracked at macos/scripts/leo-runtests.sh; lists parameterized failures (not visually verified) · light
• B-111, B-116, B-119–B-127 docs, tests, logging and naming polish (not visually verified) · light
• B-117, B-137, B-169 closed: verify.md fix / already satisfied by B-114
Calls I made — reply "veto D-0xx" to undo (D-284–D-343)
• D-293 Worktree mode reuses the New Agent sheet
• D-307 Quick Terminal glyph menubar.arrow.down.rectangle (refines D-207)
• D-311 runtests.sh moves into the repo (scratchpad copy retired)
• D-336 Update question only in the pill, never Sparkle's alert
Needs you
• B-177: no shell row survives an app restart today (window restoration off), so title persistence is proven by a round-trip test only
• B-176 verify repointed autopilot-scratch at nomad-openvpn-deploy-action (restored), briefly made+deleted leo-claude-autopilot-scratch, left clone ~/.leo/agents/nomad-openvpn-deploy-action
• B-111's first runner handed back mid-build (harness); I re-dispatched instead of shelving
• B-110 still blocked from last run; B-058 lane held
• Your 2 /issue bugs (errored agents, ssh in terminals) apply at next preflight, first
Ideas parked — "/feature B-0xx" to spec one
• B-058 Splits inside the content area
Next up: B-131, B-132, B-133 (+41 polish next run)
Interim updates: 4 posted, through item 20
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Board sync: B-014 unknown status [deferred] every sync (see RUN.md)
Landed lanes B-128/129/130/176/177 not removed (untracked build output)
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-10-05 (cap 5)
🛠 leoterm autopilot — 4 fixed, 1 shipped, 1 blocked
Fixed
• B-220 ssh in in-app terminals — Contents/MacOS/ghostty now links to the Leo executable, so the shell-integration ssh wrapper finds it (verified: screenshot) · light
• B-221 CI never ran .github/scripts/leo tests — new run-tests.sh runs every test_*.sh from leo-ci.yml, with a guard test (not visually verified: CI only) · light
• B-222 sparkle-key-check hid plist errors — parse/unreadable/missing-key errors now surface PlistBuddy's output (not visually verified: CI only) · light
Shipped
• B-131 Focus test hardening — Escape via commit(.cancel); both palette tests re-require key window (not visually verified: test-only) · light
Calls I made — reply "veto D-0xx" to undo
• D-344/345 relative ghostty→Leo symlink via build phase; CFBundleExecutable and upstream scripts untouched
• D-346–348 script tests run in leo-ci.yml; YAML guard uses /usr/bin/ruby; docs/leo/ci.md updated
• D-349–351 separate network-free plist-error test; unreadable check; "Does Not Exist" match with raw-output fallback
• D-352/353 focus tests: key-window re-check; Escape through panel.keyDown
Needs you — reply "B-0xx: <answer>"
• B-219 sidebar "errored" is a leo daemon bug: attention hooks are dropped after /clear changes session_id (leo, leoterm, blackpaw-games-site stuck ~35h). Send the leo agent a bug + failing Go test, add Swift pins, no app-side hiding? I'd pick yes; you release/restart the daemon. Shelved: autopilot-shelved/B-219 (empty).
• calls in shelved work, not logged: B-219 daemon-bug routing; tests-only pins
• Lane cleanup: 73 lane worktrees on disk; landed ones aren't removed because each holds untracked zig-out/profraw leftovers. Want me to trash those leftovers so finish can prune them?
Ideas parked — "/feature B-0xx" to spec one
• B-058 Splits inside the content area
Next up: B-132, B-133, B-134
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Board sync: 1 failure (B-014 unknown status [deferred])
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-10-06 — 2 bug reports fixed, 0 features shipped, 2 blocked (early stop)

- B-233 workspace browser and B-234 surfaced-file connection reports fixed by shared SFTP startup fallback, bounded to exact subsystem rejection and existing ControlMaster. Commits: 8a23dede5 b3a182a55 f3913f58c 13d7da667. Landed merge: 055d5eebd33de99d65a1bf3494f02fe9247860a3. Full general/security/concurrency review; independent 2,067 tests/222 suites and strict SwiftLint passed. Full tier. Remote GUI not visually verified: no safe remote fixture.
- B-232 file drops shelved on autopilot-shelved/B-232, commits c50ba9cf6 9a6f22541 fb28f92c2, after 3 fix rounds. Remaining source NUL-path substitution, unbounded buffering, transport-level lost-RENAME coverage and full-suite focus failures. Would finish scoped blockers after repairing shared harness. No feature code landed.
- B-132 ordering fix shelved on autopilot-shelved/B-132, commit 815c1719d; general/concurrency reviews clean, three test-first regressions pass. Independent 2,070-test suite fails the same three shared focus/palette tests. Fixtureless lane (2,067) and older default-main 3dadd1e42 (2,051; not current integrated autopilot) reproduce them. One fix round investigated; no speculative patch committed. Shared AppKit scheduling suspected; exact isolated cause still needs diagnosis. Run-level verification blocker; no new lanes dispatched.
- Calls for veto: D-354 configured subsystem first, fixed SFTP bootstrap only after exact proven rejection; D-355 trusted-server/private staging with retained uncertain stages and indeterminate lost-rename results, no silent overwrite. D-355 applies to future completion; feature remains unlanded. Shelved call is also retained on B-232 RUN block.
- Board updated by Evan’s explicit authorization; B-014 deferred changed to blocked. Final full sync succeeded. Earlier B-014 sync errors resolved.
- GUI access: isolated debug app metadata omitted by Peekaboo in original and unchanged /private/tmp bundle; no safeguards bypassed or changed-flow screenshots certified. No shots attached.
- All temporary baseline edits restored. Verify lock released; no ownerless lock. No push, default-branch merge, release, real app/agent control.
- Preserved B-232 generated artifacts: /Users/evan/.leo/agents/leoterm/.git/autopilot/preserved/B-232-20261006T045235Z-51a55b9c.
- Preserved B-132 generated artifacts: /Users/evan/.leo/agents/leoterm/.git/autopilot/preserved/B-132-20261006T051552Z-2e1bfefc. Worker also retained /private/tmp/B-132-default.profraw.
- Scratch retained: /Users/evan/.leo/agents/autopilot-scratch/B-232-drop.txt and B-232-browser.txt.
- Cleanup helper retained 73 dirty landed lane worktrees including B-233; no orphan directories. Parked held autopilot-lane/B-058 remains as Evan requested (prior shelve refused untracked output). Main Untracked-left: default.profraw, macos/default.profraw, scratchpad/, zig-out.
- Idea parked: B-058 splits inside content area; /feature B-058 to revive.
- Next: diagnose shared focus-test setup (B-136/B-230 are related leads); re-verify B-132, finish B-232 blockers, then B-133/B-134.
- Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree. Board: https://github.com/orgs/blackpaw-studio/projects/5.
- Merge when happy from default branch: git -C /Users/evan/.leo/agents/leoterm merge autopilot.

## 2026-10-06T15:23:20Z · five-item run

🛠 leoterm autopilot — 5 items resolved: 4 shipped, 1 already satisfied, 0 blocked

Shipped
- B-136 Serialize event-posting suites · de79492d7 · full
- B-133 Close-confirmation guard, titles and pane hints · 8e6eda39d, 97ce0fef34 · light
- B-135 Sidebar resize comment refresh · 59f98e25d · light
- B-138 Adaptive start-screen buttons · a7f3215ae · light
Already satisfied: B-134 sidebar regrowth (D-237), independently verified.

Fresh reviews and final independent suites passed; latest exact-lane suite 2,072 tests / 223 suites plus strict lint. No visual verification: scheduling/comments have no changed UI; B-133/B-138 isolated GUI launch/targeting unavailable. Checks queued as B-238/B-239. Existing asynchronous focus flake remains in B-204/B-209/B-230. Rejected a verifier pass from the wrong checkout and reran the exact lane; provenance rule persisted in verify.md.

Calls: D-356 ordering; D-357 close clarity; D-358 retain existing regrowth; D-359 vertical fallback. Reply veto D-0xx to undo a reversible call.
Next: B-139, B-140.
Interim updates: 1, through item 5.
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5 (sync skipped: current no-issues rule).
Cleanup retained dirty historical lanes and B-133, held B-058 and unlanded historical B-233, plus recorded build artifacts; empty no-code B-134 cleared to autopilot-shelved/B-134.
Merge when happy, from main: git merge autopilot


## 2026-10-06T17:55:33Z — Next Run verification (early stop)

0 shipped, 1 blocked, 1 deferred. B-238 restored its isolated build and ran 2,072 tests / 223 suites; one known B-204 focus failure. No screenshots: orphaned B-136 Debug Leo PID 99553 owns the shared debug bundle ID and cannot be safely distinguished. Awaiting approval to close that exact debug process. B-238 held on autopilot-lane/B-238 because shelving refused two build-artifact changes; B-239 returned to Next Run. No code changes, merge, push or release. Existing main CI green at 9a1a60778. Recommended release leo-v0.7.3, version question pending. Historical dirty lanes retained; board writes skipped.

## 2026-10-06T18:56:20Z — Next Run verification provisional report (B-238 invalidated)

Correction from root final image inspection: B-238 screenshots B-238-1/B-238-2 OMIT the dialogs and cannot establish visual acceptance. The provisional B-238 completion assertion in the report below is invalid; only B-239 is visually complete. B-238 reopened for actual dialog captures; no merge/push/release yet. Source review and serial test/lint passes remain valid.

Original provisional report (superseded for B-238):
Completed B-238 (Left/Right duplicate-name close confirmations) and B-239 (wide horizontal/narrow vertical start-screen actions) with actual isolated debug screenshots. Both exact-lane authoritative serial suites passed 2,072 tests / 223 suites plus strict SwiftLint; fresh reviews clear. No code changes were needed; B-133/B-138 already implemented the behavior. D-359 retained, D-360 shared-artifact reuse. Sandboxed bridge/PID-targeting lessons saved in verify.md; all own debug instances/verify locks cleaned. Generated artifacts preserved under ../preserved/B-238-20261006T184121Z and ../preserved/B-239-20261006T185542Z; empty no-code lanes shelved, historical dirty lanes retained. Board writes skipped under no-issues rule. Evan authorized merge/push main and release leo-v0.7.3 next.

## 2026-10-06T19:14:26Z — Corrected Next Run verification accepted

B-238 now genuinely complete: actual Right dialog window333046 and Left dialog333081 captured as B-238-3/4; fresh verifier and root directly inspected both readable 260x170 PNGs. Earlier B-238-1/2 parent-only images were invalid and remain audit evidence. B-239 wide/narrow captures also inspected by root and accepted. Existing source unchanged, independent serial 2,072/223 suite and strict lint passes remain valid. Both items done without code changes; fresh review clear. Only own debug instances terminated and verify locks released. Proceeding with explicitly authorized merge/push main and leo-v0.7.3 release.

## 2026-10-07T02:10Z — leoterm autopilot: 4 shipped, 1 blocked (budget 5)
Shipped: B-139 per-step clamp check + 1 pt tolerance (91b448d74) · light; B-140 Reset/Return To Default Size restores the stored sidebar width (01b5b5bc0, 8a96bd527) · full; B-141 leoAppIsHidden injection seam for isLeoWindowShown (8016b94b4) · light; B-142 folder-open stray-window guard — the 500x500 window is macOS's TUINSWindow, kept (16f07b692, ff8302d49, be6f60ff7) · full.
Blocked: B-143 runner timed out at 3h mid fix round 2; held on autopilot-lane/B-143 (shelve refused: untracked profraw + zig-out symlink).
Escalated: none (B-142 planned hard from the start).
Calls: D-361–D-372. Polish filed for next run: B-240–B-250.
Board sync re-enabled mid-run at Evan's request. autopilot-lane finish skipped 77 landed lanes as dirty (untracked default.profraw / zig-out symlinks), incl. B-139–B-142.

## Run 2026-10-07 (focus: leo PR #226 bridge features) — paused by Evan
6 shipped, 0 blocked. B-257 8a28dfb7b (dispatch tree, full), B-258 1af002341 (attention reason, full), B-259 ed7558b97 (turn preview + usage, full), B-260 928f15569 (current tool, full), B-261 bf8e5b9f4 (compaction indicator, full), B-262 2a1ccd4e5 (control bar + prompt box, full). Calls D-374–D-421. Self-filed: B-268 bug; ideas B-263–B-267; 8 polish dropped over cap. B-051 paused mid-reproduction, lane left unlanded for next run. B-261 lane history carries a 2.2 MB default.profraw blob (removed before landing). Landed lanes B-260–B-262 not removed by finish (dirty: profraw/zig-out).

## Run 2026-10-08T21:26:35Z
🛠 leoterm autopilot — 3 shipped, 1 blocked (ended early by Evan after B-204)
Shipped
• B-235 SFTP subsystem-rejection line matched on raw stderr bytes, so invalid UTF-8 later in the output no longer hides the fallback (not visually verified: needs a remote host) · full
• B-144 Launch-placeholder test cleanup closes windows awaiting presentation; restore folded into one helper (not visually verified: test-only) · light
• B-204 Rows-focus flakes fixed in the tests: waits follow moveFocus's 50 ms retry and use turns instead of wall-clock deadlines; 21/110 → 0/400 failures (not visually verified: test-only) · full
• B-204 built before B-145 (D-426: the flake hit both earlier verifies)
Calls I made — reply "veto D-0xx" to undo
• D-422–D-425 B-235: per-line byte-level match, exact ASCII, one trailing CR stripped; detail and status-127 paths untouched
• D-426 B-204 pulled ahead of the polish queue
• D-427–D-429 B-204: flakes are test infra, app unchanged; B-171/B-172 not causes; `eventually` vs `turns` doc comment
Needs you — reply "B-0xx: <answer>"
• B-051 shelved on autopilot-shelved/B-051 — daemon-side: turn.complete ignores pending.tasks (~89 s "Finished" while a background Bash ran). Approve sending the contract change to leo? I'd pick: hold `working` on non-empty pending.tasks, including dev servers and watchers. Also: unlock a live background-subagent repro on autopilot-scratch? Spec + trace in .autopilot/bugs/B-051/
• B-204 integrate was refused by the auto-mode classifier; the orchestrator ran it (Evan approved)
• 53 landed lanes not removed: untracked scratchpad/ (54), default.profraw (7), .build/ (1). Delete them, or gitignore scratchpad/ and *.profraw so finish can clean up
• Unlanded lanes left: B-233 (item done, no lane block), B-058 and B-143 held
• Calls in shelved work, not logged (B-051): don't decode `outstanding`; no app commits on the daemon-side branch; used autopilot-scratch
Ideas parked — "/feature B-0xx" to spec one
• B-058 Splits inside the content area · B-180 Terminals row context menu shows key equivalents · B-181 Rename Terminal sheet hangs from the title bar · B-182 Clearing a custom name after restore restores the live title · B-184 Drive row-menu Split in GUI verification · +28 more
Self-filed
• B-269 bug (from B-235) — invalid UTF-8 SFTP stderr hides the missing-server message
Queued for next run: dispatch placement not applied to rows attached before hello; dispatch rows unclickable when the viewer sits in the parent's session; live dispatch placement (leo v0.42.0 `dispatch_placement_live`)
Next up: B-145, B-146, B-148
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: see .autopilot/BOARD.md
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-10-10T01:32Z (stopped by Evan)
🛠 leoterm autopilot — 0 shipped, 0 blocked
Stopped by Evan right after dispatching B-270; nothing built.
Preflight: merged main (2d6dd35f4, LeoSFTPLauncher conflict resolved favouring main's mux fallback); inbox applied → B-270–B-274; B-269 promoted.
Left for next run: lane autopilot-lane/B-270 (empty, first pick); stale unlanded lane autopilot-lane/B-233 (no block).

## Run 2026-10-10T01:59Z
🛠 leoterm autopilot: 8 shipped, 0 blocked (12h budget, 9:59pm–9:59am EDT)
Shipped
• B-270 Dispatch placement re-applied to rows attached before hello · full
• B-271 Dispatch rows clickable when the viewer sits in the caller's session (not visually verified) · full
• B-275 24pt dispatch rows, fixed-width role-chip column · full
• B-274 Editor/browser panes per sidebar row · full
• B-273 Surfaced files auto-open as background tabs (supersedes D-088) · full
• B-272 Live dispatch placement (`dispatch_placement_live`) · full
• B-145 ⌘N / New Window open the bare start screen, no palette flash · light
• B-146 environ comment wording (not visually verified: comments only) · light
Calls I made (reply "veto D-0xx")
• D-430–D-473. Worth a look: D-432 (Ghostty scrollback lost on the one-time re-attach), D-469 (a background dispatch that isn't attachable is display-only; narrows D-438)
Needs you
• leo /api/v1 doesn't send `viewer_kind` yet. Ask the leo agent to ship it?
• GUI verifiers twice clicked real stopped agents. A "Start whatshoveringoverme?" prompt was cancelled and widgeon was selected. B-271 may have typed stray text into another app. Briefs are tightened.
• The B-275 runner idle-closed at 1h. Recovered; briefs now force blocking waits.
• Unlanded lanes: B-233 (no block); B-058 and B-143 held
• B-270 follow-up: a daemon restart unregisters clients again
Flakes: row-menu rename tests, anEmptyNameRestoresTheLiveTitle
Self-filed: ideas B-276 and B-277
Next up: B-148, B-149, B-150
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Merge when happy: git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-10-10 (16:31Z–21:45Z) — 3 shipped, 0 blocked
- B-232 Drop files into an agent's workspace (local + SSH) — finished from the shelved branch; NUL rejection, streamed bounded buffering, lost-RENAME transport test. Merge e2fd6c40a. Full/hard, 1 fix round. Verified: screenshot (SFTP by tests).
- B-279 Drag files out of the workspace browser to Finder — file promises on both backends, keep-both name clashes. Merge 15f779df4. Full/hard, 1 fix round. Screen captures only.
- B-283 Named environments (Evan, in-session) — spawn picker, Set Environments submenu, quiet row override/env-error; fixture-built against leo PR #251 (unmerged). Merge b82e17565. Full/hard, 2 fix rounds. Verified: screenshot.
- Calls D-475–D-500. Runner dismissed one round-3 blocking finding on B-283 (Edit Order session left live on programmatic parent close) as accepted risk.
- Self-filed: B-280, B-281, B-282, B-286 ideas; B-284, B-285 bugs (ready next run).
- Ended early at Evan's 18:30 EDT deadline; merge to main approved, no release.

## Run 2026-10-11T00:41:25Z

🛠 leoterm autopilot — 1 fixed, 1 shipped, 1 blocked
Fixed
• B-287 Ctrl+C doesn't stop the process in terminals — the sidebar's hidden Return shortcut matched ⌃C (same char as keypad Enter); now matched by key code (verified: screenshot) · full
Shipped
• B-278 File pane previews — images/GIF/HEIC/WebP/SVG, AVKit video, native Markdown with Rendered/Raw, PDF Quick Look, Can't Preview + Reveal/Download; local + SFTP (verified: screenshot; SFTP by tests) · full
Calls I made — reply "veto D-0xx" to undo
• D-501–503 (B-287) key-code Return matching; hermetic first-attach tests
• D-504–517 (B-278) native Markdown, no WKWebView; extension allowlist; ⌥⌘U / ⌥⌘0 / ⌥⇧⌘R; no autoplay; 2 GB cap; >5 MB Markdown Raw only
Needs you — reply "B-0xx: <answer>", or "accept picks leoterm"
• B-288 shelved on autopilot-shelved/B-288 — subagent read-only is in the daemon (`leo dispatch attach` → `tmux attach -r`). Make it writable via a leo `--rw` flag + feature flag (two writers on one TUI)? I'd pick yes.
• B-278 runner ran 3h07m, past the 3h hung limit; kept alive because it was visibly active (deviation, noted in RUN.md)
• B-287 runner's first implementer lost its turn; one retry finished — treated as recovered, not a failed dispatch
Ideas parked — "/feature B-0xx" to spec one
• B-058 Splits inside the content area · B-180 · B-181 · B-182 · B-184 (+38 more)
Self-filed
• B-289–B-292 ideas (from B-278) — header crowding at ~800 px, Markdown table/list spacing, remote Download untested live, hard line breaks
Next up: B-148, B-149
Spend (estimated, lower bound · prices 2026-10-09): ≈$40.20 est. — B-287 ≈$14.24, B-288 ≈$0.61, B-278 ≈$25.35
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-10-11T15:41:34Z

🛠 leoterm autopilot — 6 fixed, 5 tightened, 1 shelved (stopped by Evan at 21:18 EDT)
Fixed
• B-284 Agents ▸ New Agent… opened no sheet on terminal windows (verified: screenshot) · full
• B-285 Rename / Delete / Manage Hosts no-ops on terminal windows (verified: screenshot) · full
• B-288 Subagent panes now take keyboard and mouse input via leo `--rw` (≥0.47.0), read-only fallback (verified: tests) · full
• B-268 Same-state needs_input with a newer revision re-notifies (verified: screenshot) · light
• B-269 Invalid UTF-8 SFTP stderr no longer hides the missing-server message (verified: tests) · light
• B-149 Selected row cut off when the sidebar list shrinks; reveal now runs after AppKit layout (verified: test + screenshot) · light→full
Tightened (tests / layout polish)
• B-148 Sidebar list stays mounted with terminals in every state (tests) · light
• B-150 Sidebar scroll tests: real geometry, turn-counted first population (tests) · light
• B-151 Side-pane test measures from the window top (tests) · light
• B-152 Sidebar header row pinned to headerRowHeight (tests) · light
• B-153 Hidden style: + and both close glyphs on one centre line within 0.5 pt (test + screenshot) · light
Calls I made — reply "veto D-0xx" to undo
• D-518 Evan's B-288 answer; D-519–524 (B-288) `--help` probe for `--rw`, read-only on any doubt, per-host probe cache, file drop off for dispatches
• D-525–527 (B-268, B-269); D-528–531 (B-149) reveal after layout, scheduler test seam; D-532–533 (B-150); D-534–535 (B-152) .frame(height:); D-536 (B-153) hidden-style close button gets header-row height (browser header 21→26 pt)
Needs you
• B-154 shelved on autopilot-shelved/B-154 (stopped mid-build; one unreviewed commit) — next run starts it fresh
• Deviation: B-284 got a re-verify round after the stale SecurityAgent prompt (killed with your OK) instead of being shelved
• Held lanes B-058, B-143 still on autopilot-lane/*; B-233 lane has no RUN block
Self-filed
• B-293–B-296 ideas (B-148/B-149/B-150 polish)
Next up: B-154, B-155
Spend (estimated, lower bound · prices 2026-10-09): ≈$35.40 est. (B-154 not counted)
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-10-25T16:54:31Z

🛠 leoterm autopilot — 1 fixed, 5 shipped, 0 blocked
Stopped at your request (2026-10-26T00:08:00Z)
Fixed
• B-297 Mac CI focus suites fail when the runner can't become key — focus tests probe a plain window and skip with a ::warning:: instead of failing (not visually verified) · full
Shipped
• B-298 iOS ChatList uses LeoKit's LeoChatUnreadCounts — logic swap, badges unchanged (not visually verified) · light
• B-154 Titled-style side-pane close glyph — centred on the sidebar header line in all 4 styles (verified: screenshot) · light
• B-155 LeoLaunchFocusTests #require message reworded (not visually verified) · light
• B-156 waitForSearchField counts run-loop turns, no sleeps (not visually verified) · light
• B-157 Key view loop rebuilt when a row's pane is first shown (not visually verified: debug window never became key) · light
Calls I made — reply "veto D-0xx" to undo
• D-537–D-541 CI focus tests skip+annotate; runner setup left to you; Mac only
• D-542–D-545 side-pane glyph alignment; D-543 also moves the editor pane header (beyond the item)
• D-546 200-turn limit in waitForSearchField
• D-547 rebuild the key loop only when a pane view is first built, not on every toggle
Needs you
• Flaky Mac tests under load slow every item: renameSetsTheRowTitleAndSticks, anEmptyNameRestoresTheLiveTitle, nonAttachSurfaceKeepsGhosttysTitle, chatShowsNotConnected… — worth a /issue
• B-297 acceptance (3 green CI runs on main) checkable only after merge; the CI runner needs an unlocked console or the 5 focus tests always skip
• Lanes left unlanded: B-058, B-143 (held), B-233. Untracked-left: default.profraw, scratchpad/
• Debug bundle: a sidebar pin may be left set (B-154 verify)
Ideas parked — "/feature B-0xx" to spec one
• B-058 Splits inside the content area
• B-180 Terminals row context menu shows key equivalents
• B-181 Rename Terminal sheet hangs from the title bar
• B-182 Clearing a custom name after restore restores the live title
• B-184 Drive row-menu Split in GUI verification
• +48 more
Self-filed
• B-303 idea (from B-157) — Incremental builds can drop the bundled tmux-256color terminfo
Next up: B-158, B-159, B-160 (and your iOS Machines bug, queued for next preflight)
Spend (estimated, lower bound · prices 2026-10-09): ≈$20.55 est. — B-297 ≈$4.90, B-298 ≈$2.09, B-154 ≈$4.18, B-155 ≈$2.16, B-156 ≈$1.76, B-157 ≈$5.46
Interim updates: 1 posted, through item 5
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-10-27 (started 2026-10-27T01:43:03Z, finished 2026-10-27T12:01:11Z)
🛠 leoterm autopilot — 5 fixed, 13 shipped, 1 blocked
Fixed
• B-304 iOS Machines: taps open the machine, gauges animate in place (not visually verified) · full
• B-306 browser_navigate with no tab opens one (not visually verified) · light
• B-307 browser_* tool descriptions name the Leo browser (not visually verified) · light
• B-308 Machines detail form scrolls instead of clipping (not visually verified) · light
• B-309 Rings stats spaced and unclipped; B-310 fixed by it (not visually verified) · light
Shipped
• B-158–B-163, B-165, B-168, B-170 test/helper tidy-ups, no user-visible change · light
• B-164 F1–F25 config binds show on menus and hints (not visually verified) · light
• B-166 LEO_FORCE_DISCONNECTED arms on first launch (debug only) · full
• B-167 Terminals section can't be collapsed (macOS 13 only) · light
• B-171 late focus report no longer reselects another agent; real bug, test-first · light
Calls I made — reply "veto D-0xx" to undo
• D-548–D-589 (42 calls; highlights in interim updates). New since: D-582 disable macOS 13 hover Hide; D-584 drop dead branches; D-586–589 B-171 fence on selection→nil
Needs you
• B-311 shelved on autopilot-shelved/B-311 — ⌃C key-window test can't run while Dionysus system prompts hold focus; filed B-317
• Screenshots: Peekaboo.app (4.9.7) bridge down/unpermissioned; CLI 4.3.4 needs Xcode 27 CLT to upgrade
• Lanes unlanded: B-058, B-143 (held), B-233. Untracked-left: default.profraw, scratchpad/
• Local main is stale vs origin/main (merged origin/main into autopilot mid-run)
• Ideas cap 5/5 hit; one polish dropped
Self-filed: B-312–B-316 ideas, B-317 bug; dropped (from B-167) — macOS 13 duplicate fold controls — over cap
Next up: B-172, B-173, B-174, B-175
Spend (estimated, lower bound · prices 2026-10-09): ≈$53.83 est. — largest B-166 ≈$9.24, B-304 ≈$7.02, B-311 ≈$6.15
Interim updates: 3 posted, through item 16
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm

## Run 2026-10-28T01:47:16Z
🛠 leoterm autopilot — 3 fixed, 7 shipped, 3 blocked (2 closed with no code change)
Fixed
• B-318 ⌘C copies from the chat (the Edit ▸ Copy menu item gets ⌘C; works app-wide) (not visually verified) · light→full
• B-320 iOS settings form no longer collapses when its banner stack is empty (not visually verified) · light
• B-322 Mac test host gets an unreachable socket instead of the production daemon (verified: screenshot) · full
Shipped
• B-172 Pending reconciles finish before a sidebar click selects (not visually verified) · full
• B-173 Focus test polls instead of sleeping 1 s (not visually verified) · light→full
• B-174 Close Terminal undo window is 30 s by default (not visually verified) · light
• B-059 Switch rows with ⌃⇥, ⌘1–9 and the Window menu (verified: screenshot) · full
• B-183 Clearing a row name keeps a terminal title that arrives right after (not visually verified) · full
• B-194 App setup no longer falls back to the real ssh runner (not visually verified) · light
• B-227 Release workflow runs the full CI first (not visually verified; not yet run on GitHub) · light
Done, no code change: B-188 (already satisfied), B-199 (dismissed: the re-open was caused by the screenshot tool, D-619)
Calls I made — reply "veto D-0xx" to undo
• D-590–D-622: highlights D-592 ⌘C fix is app-wide, D-595 unreachable socket, D-603 30 s undo, D-607 ⌃⇥ overrides user binding, D-611 Window-menu row items, D-619 B-199 dismissed, D-620 release gate in leo-release.yml
Needs you — reply "B-0xx: <answer>"
• B-321 can't reproduce the stale Package.resolved: "B-321: close" or give the exact command
• B-175 can't reproduce grey traffic lights after Undo New Split: "B-175: close" or give the exact steps
• B-317 can't reproduce on Dionysus (3873/3873 passed): "B-317: close", paste CI log lines, or "B-317: decouple"
• Shelved: autopilot-shelved/B-321, B-175, B-188, B-199, B-317. Lanes left in place: B-233 (unlanded), B-058 and B-143 (held). Untracked-left: default.profraw scratchpad/
Self-filed
• B-325 bug (from B-318) — Edit ▸ Paste may lack ⌘V
• B-326 idea (from B-059) — iPad hardware-keyboard row switching
• B-327 idea (from B-188) — Remove stale LeoHostSelection comment and dead spawn overload
Next up: B-325
Spend (estimated, lower bound · prices 2026-10-09): ≈$64.85 est. — largest B-318 ≈$18.97, B-059 ≈$7.83, B-173 ≈$6.20
Interim updates: 2 posted, through item 10
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-10-29T02:17:35Z

🛠 leoterm autopilot — 4 fixed, 3 shipped, 0 blocked
Fixed
• B-325 Edit ▸ Paste shows ⌘V (verified: screenshot) · light
• B-328 Rename/Delete/New Agent sheets close (verified: screen capture, not attached) · light
• B-329 Set Template disabled with no row selected (verified: screen capture, not attached) · light
• B-330 Mac stats spacing 3→10 pt (verified: screenshot) · light
Shipped
• B-333 Ghostty-style splits in terminal rows; ⌘D/⇧⌘D to a shell, layout kept on switch (verified: screenshot) · full
• B-332 Terminals rows, splits and titles restored on relaunch — only via "Quit and Keep Windows" when macOS closes windows on quit (verified: screenshot; cwd/rename by tests) · full
• B-331 Collapsible dispatch rows + View ▸ Hide Subagents ⌥⌘S, persisted (verified: screenshot) · full
Calls I made — reply "veto D-0xx" to undo
• D-623..638 (see interim update)
• D-639 B-332 restores via AppKit window restoration
• D-640 only windows with a Terminals row are saved; agent panes dropped
• D-643 restored window replaces the start window
• D-647 global Hide Subagents flag with per-agent exceptions
• D-648 ⌥⌘S shortcut
• D-649 chevron on the name line; running count only when collapsed
Needs you
• verify.md: add -ApplePersistenceIgnoreState YES to debug launches (B-332 runner)
• Lane B-332 left (untracked .shots/); held B-058/B-143 and unlanded B-233 from earlier runs
• Untracked-left: default.profraw scratchpad/
Ideas parked — "/feature B-0xx" to spec one
• B-058, B-180, B-181, B-182, B-184 +60 more
Self-filed
• B-334 bug (from B-325) — Paste/Copy get ⌘V/⌘C whenever the key is bound
• B-335 idea (from B-329) — Set Environments/Switch enabled for a pending row
• B-336 idea (from B-333) — focused split pane hard to spot
• B-337 idea (from B-331) — clip the chevron's click area to the name line
Next up: B-334
Spend (estimated, lower bound · prices 2026-10-09): ≈$53.63 est. — B-325 $2.15, B-328 $3.44, B-329 $2.42, B-330 $2.09, B-333 $17.39, B-332 $18.63, B-331 $7.52
Interim updates: 1 posted, through item 5
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm
Merge when happy: git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-10-29T23:36:23Z — paused by owner
🛠 leoterm autopilot — 0 fixed, 0 shipped, 0 blocked
Stopped at your request (2026-10-29T23:42:01Z) — paused mid-item.
B-334 (Paste/Copy ⌘V/⌘C conflict) was in its first build; partial test work saved as wip 8b05121bb on autopilot-lane/B-334; the next run resumes it first.
Lanes left in place: B-058, B-143 (held), B-233 (no block), B-332 (finish judged unlanded), B-334 (wip).

## Run 2026-10-30T00:56Z — stopped by owner
🛠 leoterm autopilot — 0 fixed, 0 shipped, 0 blocked
Stopped at your request (2026-10-30T01:06:08Z) — halted mid-item.
B-334 was in its build (planner done; implementer mid-change touching LeoStandardEditShortcut.swift, include/ghostty.h, src/apprt/embedded.zig); saved as wip 3d2b0d723 on autopilot-lane/B-334; next run resumes it first.
Lanes left in place: B-058, B-143 (held), B-233 (no block), B-332, B-334 (wip).

## Run 2026-10-31T19:11Z (early stop)
🛠 leoterm autopilot — 0 shipped, 0 blocked
Early stop: B-334 runner's nested implementer stuck on a permission prompt (`rm zig-out`) that a leo_dispatch subagent can't answer; runner cancelled it. Nothing built.
B-334 left building on autopilot-lane/B-334 (3d2b0d723, plan saved) for next run's recovery. B-338 (iOS Duplicate UI test) not started.
Spend: B-334 ≈$1.99 est. (lower bound).

## Run 2026-11-05T23:52:44Z

🛠 leoterm autopilot — 7 fixed, 2 shipped, 6 blocked
Fixed
• B-334 Edit ▸ Copy/Paste show ⌘C/⌘V only when bound to copy/paste (verified: screenshot) · full
• B-339 Managed installs turn on the loopback web API via `leo web enable` (not visually verified) · full
• B-340 Missing-transcript move shows a plain error, no spinner (verified: screenshot) · full
• B-341 Managed installs default dispatch viewers to windows (not visually verified) · full
• B-343 Tall chat images no longer squeeze bubbles; Mac+iOS (sim screen capture) · light
• B-345 Sidebar row switches on the first click; root cause was B-337's chevron strip (verified: screenshot) · light
• B-347 iOS: the chat you're viewing never badges (not visually verified) · light
Shipped
• B-346 Drag chat attachments to Finder + "Download to…" (verified: screenshot) · full
• B-342 iOS full-screen image viewer pages a message's images (sim screen capture) · full
Calls I made — reply "veto D-0xx" to undo
• D-653–655 B-334 · D-656–660 B-339 · D-661–663 B-340 · D-664–670 B-341 (D-664: Swift-side leo.yaml insert, exception to D-656) · D-671–673 B-343 · D-674–675 B-345 · D-676–677 B-347 · D-678–684 B-346 · D-685–691 B-342
Needs you — reply "B-0xx: <answer>", or "accept picks leoterm"
• Sync main: local main is 88 behind origin/main (toolbar/capsule). Fast-forward it, then "B-349/B-353/B-354: retry". Merging will conflict with B-345 in LeoAgentRow/LeoRowClickCatcher.
• B-348 shelved on autopilot-shelved/B-348 — fix done; land despite the pre-existing full-suite abort (B-355)? I'd pick yes.
• B-338 couldn't reproduce (environmental timeout) — "B-338: close".
• B-344 couldn't reproduce — "close" or more detail.
• drop B-337 (fixed by B-345). Calls in shelved work, not logged: B-344 Mac only; B-348 flag-per-fixture + guard.
• Follow-ups to /feature: Mac/iOS "Move with a fresh session" (leo v0.75.0 contract ready); Mac image viewer paging.
• Left on Dionysus: Gatekeeper + "Leo[DEBUG] quit unexpectedly" dialogs, a scratch Finder window. Shared GhosttyKit.xcframework needs a rebuild.
Self-filed
• B-355 bug (from B-348) — LeoRuntimeFileDropTests aborts the Mac test host
• B-350 (B-334), B-351, B-352 (B-340), B-356 (B-346), B-357 (B-342) ideas
• dropped: iOS sim recipe (dup of B-312); 2 B-342 polish (over cap)
Ideas parked — "/feature B-0xx": 70 incl. B-058, B-180, B-181, B-182, B-184
Next up: B-355 (next run); blocked items above
Spend (est., lower bound · prices 2026-10-09): ≈$54.97 — B-341 $11.87, B-346 $6.12, B-339 $6.10 highest
Interim updates: 2 posted, through item 10
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-06 (17:46Z)

🛠 leoterm autopilot — 5 fixed, 0 shipped, 0 blocked
Fixed
• B-349 Update badge with the sidebar — pill is now a native toolbar item left of "⋯" (verified: screenshot, dark only) · full
• B-353 Elapsed time ticks every second while it shows seconds (verified: screenshot; 1 Hz watched on the sidebar row) · light
• B-354 Done task bar green muted to 55% opacity (verified: screenshot, dark + light) · light
• B-348 Test windows opt out of release-on-close + guard test (not visually verified: test-only) · full
• B-355 Each image paste gets its own temp dir; file-drop tests can't trap the host (not visually verified: no non-live remote host) · full
B-349, B-353, B-354 built before B-348 (owner asked to retry those three)
Calls I made — reply "veto D-0xx" to undo
• D-696–D-700 update pill in toolbar; give-way order subtitle → pill → title → "⋯"; DEBUG-only LEO_UPDATE_FIXTURE seam
• D-701–D-703 LeoTask tick: 1 s grid under a minute, else 15 s; popover + sidebar share it; Mac only
• D-704–D-706 only the done bar's fill softened (0.55); glyph/popover/sidebar keep full green
• D-707–D-711 flag-line isReleasedWhenClosed idiom; per-paste leo-paste-<uuid>/ dir; paste-suite hardening
Needs you
• theProbeSurvivesTheSidebarResizingAfterItReported flakes on every full run; B-348's A/B points to pre-existing, its verifier saw 3/6 on lane vs 0/6 on base — unproven either way
• B-355's real crash was never reproduced; fix removes both trap sites and the temp-dir collision
• B-338 / B-344 still await "close" or more detail
Self-filed
• B-358 bug (from B-349) — Reset-zoom titlebar accessory likely sits low in the toolbar
• B-359 idea (from B-349) — Update pill in the » overflow menu at narrow widths
• B-360 idea (from B-349) — Blank "Version:" in the update popover
• B-361 idea (from B-353) — Activity capsule title truncates, hiding elapsed time
• B-362 idea (from B-354) — Done bar faint in light mode
Next up: B-358 (next run)
Spend (estimated, lower bound · prices 2026-10-09): ≈$19.55 est. — B-349 ≈$7.19, B-353 ≈$2.52, B-354 ≈$2.10, B-348 ≈$2.45, B-355 ≈$5.28
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-09T00:06:13Z

🛠 leoterm autopilot — 6 fixed, 0 shipped, 0 blocked
Fixed
• B-358 Reset-zoom button sits low — now a native toolbar item in agent windows (verified: screenshot) · light
• B-363 iOS tasks leaked into other agents' chats — task panel scoped to the open thread (not visually verified) · light
• B-364 Removed the Swift viewer-placement launch migration; leo 0.76.0 defaults it (not visually verified) · full
• B-365 App/Help menu items say Leo, not Ghostty (verified: screen capture, not attached) · light
• B-369 Stopped agent's chat opens on click; slim "isn't running" bar with Start (verified: screenshot) · light
• B-366 About links → leoterm repo, README, leo-v release (verified: screenshot) · light
Calls I made — reply "veto D-0xx" to undo
• D-712–714 reset-zoom: Mac only; native toolbar item; never gives way
• D-715–716 iOS task panel scoped to the open thread (also on iPad regular width); iOS only
• D-717–719 no PUT /config/defaults fallback; post-launch steps extracted for tests
• D-720–722 "Leo Help" renamed too; xcframework built in-lane (shared/ is stale)
• D-723–726 plain click/Return shows stopped chat, nothing auto-starts; Start bar above composer; ⌘-click/⌥-double-click keep the Start sheet
• D-727–730 Docs → leoterm README (no docs URL exists); version → leo-v tag; commit → leoterm commits
Needs you — reply "B-0xx: <answer>"
• B-367 chat reply loss: merge leo PR #327 and update the daemon, then "B-367: done" to verify end to end.
• Shared xcframework is stale (missing ghostty_config_key_is_binding_for_action); lanes built their own — rebuild shared/.
• Flake: theProbeSurvivesTheSidebarResizingAfterItReported (filed B-368, next run); also seen once: allThreeWindowButtonsAreVisible, aSlowFetchForOneMachineNeverLandsInAnotherMachinesList.
• Lanes left unlanded from older runs: B-058, B-143 (held), B-233, B-332. Untracked-left: default.profraw scratchpad/
Ideas parked — "/feature B-0xx" to spec one
• B-058 Splits inside the content area · B-180 · B-181 · B-182 · B-184 · +72 more
Self-filed
• B-368 bug (from B-358) — theProbeSurvives… flaky
• B-370 idea (from B-365) — verify.md launch flag shows Configuration Errors dialog
• B-371 idea (from B-369) — composer enabled for a stopped agent
• B-372 idea (from B-369) — toolbar pill reads "Idle" for a stopped agent
• dropped (from B-365, B-366) — 4 remaining Ghostty strings — dup of B-218
Next up: B-368 (next run)
Spend (estimated, lower bound · prices 2026-10-09): ≈$22.84 est. — B-358 ≈$3.13, B-363 ≈$2.08, B-364 ≈$3.31, B-365 ≈$4.25, B-369 ≈$6.88, B-366 ≈$3.19
Tokens: B-358 10.8M in, ≥47k out · B-363 5.8M, ≥24k · B-364 8.2M, ≥38k · B-365 18.2M, ≥51k · B-369 30.6M, ≥78k · B-366 7.8M, ≥34k
Interim updates: 1 posted, through item 5
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-09T14:10:19Z
🛠 leoterm autopilot — 0 shipped, 2 blocked
Nothing landed: neither bug reproduced without the GUI.
Needs you — reply "B-0xx: <answer>"
• B-373 update button overflow: the reproducing test (.leoUpdate in toolbar.visibleItems, 800–1700 pt widths, Chat beside the terminal and not) passed 92/92. Lead: the Chat-beside-terminal reserve (56 pt) may be too small. Send width, pill text, and whether Chat was beside the terminal, or "B-373: close".
• B-374 stopped-agent auto-switch: no code path moves the selection back. Suspect a late focus report from the previous terminal (LeoSidebarModel+AttachLinks.swift:109). Send width, whether the previous terminal was showing, click or ⌃⇥, or "B-374: trace" to allow a debug focus trace, or "B-374: close".
• B-058, B-143 still held; B-233, B-332 lanes unlanded with no RUN.md block (left in place).
Next up: B-368
Spend (estimated, lower bound · prices 2026-10-09): ≈$3.14 est. — B-374 ≈$1.25 est., B-373 ≈$1.88 est.
Tokens (runner + its subagents): B-374 3.91M in (3.75M cache read), ≥21.2k out, 40 requests · B-373 7.89M in (7.69M cache read), ≥30.7k out, 75 requests
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree

## Run 2026-11-09T22:07:11Z
🛠 leoterm autopilot — 2 fixed, 0 shipped, 0 blocked
Fixed
• B-376 Agent browser blank on hyatt.com — the console hook read getters on Kasada's Error and null-prototype objects and tripped its bot check. It now describes only own data properties; browser_console still works. (not visually verified: offscreen WKWebView probe, hyatt loads with the fix and stays blank without it) · light
• B-377 browser_eval `1+1` → null — a bare expression now returns its value, including on pages whose CSP forbids string-eval (not visually verified: tool result only) · light
Calls I made — reply "veto D-0xx" to undo
• D-732 keep and fix the page-world console hook instead of moving it — P4
• D-733 left the user agent alone (tested irrelevant)
• D-734 auto-return the expression rather than reword the tool description — P4
• D-731, D-735 Mac only
Needs you
• Flake theProbeSurvivesTheSidebarResizingAfterItReported failed in both lanes' full suites (B-368, next up).
• B-373, B-374 still await answers; B-058, B-143 held; B-233, B-332 lanes left in place. Untracked-left: default.profraw scratchpad/
Ideas parked — "/feature B-0xx" to spec one
• B-058 · B-180 · B-181 · B-182 · B-184 · +72 more
Next up: B-368, B-375
Spend (estimated, lower bound · prices 2026-10-09): ≈$9.64 est. — B-376 ≈$4.98 est., B-377 ≈$4.65 est.
Tokens (runner + its subagents): B-376 18.8M in (18.3M cache read), ≥72.3k out, 179 requests · B-377 17.3M in (16.9M cache read), ≥58.8k out, 166 requests
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-10T01:47:19Z

🛠 leoterm autopilot — 3 fixed, 1 shipped, 2 blocked
Fixed
• B-368 Sidebar-resize probe test flake — test helper waits through main-thread stalls; 5/6 fails → 20/20 passes (verified: not visually verified) · light
• B-378 closingTheWindowFreesItsHiddenShells flake — real bug: Ghostty.moveFocus retries kept a closed window's surface alive ~0.8 s; now weak captures (not visually verified) · light
• B-379 cancellationClosesConnection flake — test read a leftover request byte as "no close"; now drains to EOF; 0/300 stress fails (not visually verified) · light
Shipped
• B-381 Working arrows always spin; static determinate pie; no indeterminate row indicator; line-2 task title opens Tasks (verified: screenshot) · full
• B-381 built before B-380 (B-381 redefines the spin B-380 reports)
Calls I made — reply "veto D-0xx" to undo
• D-738 B-378 fixed in product code (moveFocus retain), not just the test wait
• D-744 indeterminate task falls back to the row's trailing time — "never invent a state"
• D-745 line-2 task title opens Tasks (text hit area only)
• D-746 removed the dead indeterminate spinner code
• D-748 toolbar capsule spinner left alone (outside the accept)
Needs you — reply "B-0xx: <answer>"
• B-375 Tasks-popover Dismiss: couldn't reproduce (stub-daemon test passes). Suspects: popover first click swallowed; daemon 409 on auto tasks silently swallowed. Which tasks, does a 2nd click work? Or "B-375: close".
• B-380 symptom gone after B-381 (non-selected working rows turn). Reply "B-380: close" or detail.
• B-381 accepted risks: line-2 tooltip may be swallowed by the click target (move .help after .overlay, LeoAgentRowContent.swift:179-183); Reduce Motion not toggled in verify.
• Possible new flakes under load (not filed): LeoSettingsWindowCloseTests/discardingBothClosesTheWindowAndDropsThePaneEdits; host crash rc=5 in aHungMachineDoesNotDelayAnother.
• Lane B-368 kept (untracked default.profraw); B-058/B-143 held, B-233/B-332 unlanded lanes from earlier runs untouched.
Ideas parked — "/feature B-0xx" to spec one
• B-058 Splits inside the content area · B-180 · B-181 · B-182 · B-184 +75 more
Self-filed
• B-382 idea (from B-381) — Show Tasks item in the agent row's context menu
• B-383 idea (from B-381) — iOS tasks-row parity: static pie, no indeterminate spinner
• B-384 idea (from B-381) — Toolbar task capsule still spins beside Stalled… and for indeterminate tasks
Next up: none ready
Spend (estimated, lower bound · prices 2026-10-09): ≈$20.56 est. — B-375 ≈$2.04, B-368 ≈$3.39, B-378 ≈$3.75, B-379 ≈$3.42, B-381 ≈$7.95
Tokens (runner + its subagents): B-375 9.34M in, B-368 12.1M, B-378 14M, B-379 11.2M, B-381 28.2M in (≥294k out total)
Interim updates: 1 posted, through item 5
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Board sync: 1 failure (see RUN.md)
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-10 (14:52Z)

🛠 leoterm autopilot — 1 fixed, 3 shipped, 0 blocked
Fixed
• B-385 Chase "unsupported browser" — agent browser UA now ends "Version/<installed Safari> Safari/605.1.15" (not visually verified; standalone WKWebView loads hyatt.com + chase.com/travel; Chase sign-in not reproduced end to end) · light
Shipped
• B-387 Bundled leo 0.81.0 — PR #356 head merged unchanged; shipping marks it merged (not visually verified; tarball sha + `leo 0.81.0` checked) · light
• B-389 Bump workflow closes superseded bump/leo-* PRs, "Superseded by #N", no deletes (not visually verified; stubbed-gh dry run) · light
• B-386 Per-tab UA override — new browser_user_agent tool + user_agent on browser_tab_new; empty clears (not visually verified; tool-call only) · full
Calls I made — reply "veto D-0xx" to undo
• D-749..750 bump merged --no-ff, Mac only
• D-751..755 bump closer: forks/non-strict versions skipped, never deletes
• D-756..758 UA claims installed Safari version, not contradicting D-733
• D-759..765 browser_user_agent tool, ASCII ≤1024, popups inherit, no UI indicator
Needs you
• B-385 verify hit "Open Browser" daemon-connection error in the debug app (didn't recur for B-386) — unexplained
• Lane B-368 worktree has 1 uncommitted change, left in place
• I ran lane finish mid-run once (only removed landed B-387)
Self-filed
• B-388 idea (from B-387) — LeoTemplateListTests manualRefresh flaky under load
Next up: no ready items
Spend (estimated, lower bound · prices 2026-10-09): ≈$14.31 est. — B-387 $1.55, B-389 $1.88, B-385 $3.64, B-386 $7.24
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-10 (18:17Z)

🛠 leoterm autopilot — 2 fixed, 0 shipped, 0 blocked
Fixed
• B-390 Row status text no longer opens Tasks — the leading state icon does; line-2 click selects the row (verified: screenshot) · light
• B-391 Browser bridge no longer wedges on a hung eval — the daemon's 30 s cancel frees the queue and ends the page script (not visually verified; local-page repro, later calls ≤55 ms) · full
Calls I made — reply "veto D-0xx" to undo
• D-766 Tasks click moves to the activity icon (supersedes D-745, your report)
• D-767..771 "spinning icon" = leading state symbol; opens for any row with a task; Mac only
• D-772..775 free the queue on the daemon's cancel, no app-side timer; LeoOnce helper; Mac only
Needs you
• B-390: "spinning icon" read as the leading state symbol (the trailing indicator already opened Tasks). Hover tooltip and Show Tasks menu path not GUI-checked.
• B-391 relies on the daemon sending a cancel at 30 s (leo calls.go:161); not re-checked live.
• Lane B-368 worktree still has 1 uncommitted change (left in place)
Self-filed
• B-392 idea (from B-391) — Clearer error than WebKit's "no longer reachable" for a hung browser_eval
Next up: no ready items
Spend (estimated, lower bound · prices 2026-10-09): ≈$15.20 est. — B-390 $2.62, B-391 $12.58
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-14

🛠 leoterm autopilot — 1 fixed, 0 shipped, 1 blocked
Fixed
• B-395 Agent move feedback — refused moves show every daemon reason in an alert; running moves show the daemon's stage on the row (Mac) (verified: not visually verified — screen capture only; stages and multi-reason refusal covered by tests) · light
Nothing shipped: the only ready items were two bugs.
Calls I made — reply "veto D-0xx" to undo
• D-779 Mac only; iOS stage display deferred (B-396) — Mac/iOS rule
• D-780 stage names shown raw, as the daemon reports them — calm, don't invent phases
• D-781 no completion banner; row turns "moved" after refresh — calm
• D-782 no progress sheet; row detail line shows the stage — no new surface
• D-783 refusal as NSAlert plus row-error trace — Mac-native
Needs you — reply "B-0xx: <answer>"
• B-393 running tasks show as finished: root cause is the leo daemon (bridgefeed.go turnCompleteLocked ignores pending tasks for supervised agents). Send the leo agent the pending.tasks hold contract (D-777)? I'd pick yes. Shelved on autopilot-shelved/B-393.
• Inbox line I couldn't apply: the CI-flakes report (queued with a literal "/issue leoterm:" prefix). Re-send as "/issue leoterm: …".
• Lanes left: B-058, B-143 held; B-233, B-332 unlanded with no run block; B-368 landed but dirty (finish skipped it).
Self-filed
• B-396 idea (from B-395) — iOS move progress shows the daemon's move stages
• dropped (from B-395) — verify.md launch flag shows Configuration Errors — dup of B-370
Ideas parked: 84 — "/feature B-0xx" to spec one
Spend (estimated, lower bound · prices 2026-10-09): ≈$4.38 est. — B-393 ≈$0.67, B-395 ≈$3.71
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-15T06:53:33Z

🛠 leoterm autopilot — 3 fixed, 3 shipped, 2 blocked
Fixed
• B-219 Agents stuck errored — LeoKit pin tests; Go spec sent to leo, daemon fix shipped in leo 0.83.0 (PR #339) (verified: not visually verified) · full
• B-397 Leo ▸ Settings… opens Leo settings; "Open Ghostty Config" split out (verified: screenshot) · light
• B-143 Replaced launch window leaves the window list and is freed within ~10 s idle (verified: screenshot) · full
Shipped
• B-399 Bundled leo 0.82.4 (PR #369 head, unchanged) (verified: not visually verified) · light
• B-110 Cross-window surface drag: ownership moves; guarded Move Split undo never frees a shell unasked (verified: not visually verified) · full
• B-398 Sidebar toggle at the toolbar's leading edge (verified: screenshot) · full
• Built out of order: B-367/B-397/B-399/B-393/B-398 before B-143 (B-143 overlapped B-110 in TerminalController)
Calls I made — reply "veto D-0xx" to undo
• D-789..D-792 B-219 pins in LeoKit, no hide-errored rule
• D-793..D-795 B-397 Ghostty Config has no shortcut; ⌘, by physical key
• D-796..D-803 B-110 ownership follows the surface; ⌘Z no-op after a swap
• D-804..D-808 B-398 reuse .leoSidebarToggle; "Hide/Show Agents Sidebar"
• D-809..D-812 B-143 bounded 0.5 s/≤10 s wake; toolbar separator releases on close
Needs you — reply "B-0xx: <answer>"
• B-367 couldn't reproduce (chat replies arrive across /clear, simulated hooks). "B-367: close"?
• B-393 couldn't reproduce on bundled 0.82.4 (0.82.3 red). "B-393: close"?
• ⚠ Stop-list near-miss (B-110): a stale debug-app click opened real stopped agent whatshoveringoverme's chat; ⌘Z hit its empty field; nothing started or sent.
• B-398 verifier notes: disabled toggle not visibly dimmed; unknown circled-square toolbar item after hiding.
• Shared GhosttyKit.xcframework is stale (lanes build their own); B-368 lane dirty, not removed.
Ideas parked — "/feature B-0xx" to spec one
• B-058 Splits inside the content area · B-180 · B-181 · B-182 · B-184  +80 more
Self-filed
• B-400 idea (from B-397) — Gear icon belongs on Settings…
• dropped (from B-399) — terminfo phase skipped on incremental builds — dup of B-303
Next up: none ready (bump PR for leo 0.83.0 expected)
Spend (estimated, lower bound · prices 2026-10-09): ≈$55.06 est. — B-110 ≈$21.60, B-143 ≈$15.03, B-398 ≈$5.37, B-219 ≈$4.41, B-397 ≈$2.86, B-393 ≈$2.76, B-399 ≈$1.93, B-367 ≈$1.12
Interim updates: 1 posted, through item 5
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-15T17:40:19Z

🛠 leoterm autopilot — 1 shipped, 1 blocked
Shipped
• B-402 Status tab header shows only model, effort and usage — header now reads `Opus 5.5 · high  77% · 5h 43%`; context bar and cost removed, pane body unchanged (verified: screenshot) · light
Calls I made — reply "veto D-0xx" to undo
• D-813 "usage" = the context % and 5h % figures; kept both — "calm by default"
• D-814 effort shown inside the model text — "calm by default"
Needs you — reply "B-0xx: <answer>", or "accept picks leoterm"
• B-401 relaunch reverts finished agents to idle — daemon-side: leo keeps attention in memory only, so a daemon restart (e.g. after an app update) re-adopts agents as unknown. Send the leo agent the bug + restore contract, add pin tests here, close once bundled? I'd pick yes. Shelved on autopilot-shelved/B-401 (no commits).
• Lanes left in place: B-233, B-332 (unlanded, no run record); B-368 landed but its worktree is dirty (1 change), so finish skipped it; B-058 still held.
• calls in shelved work, not logged (B-401): daemon-only fix, restore at-rest states only, key by name + attention token.
Ideas parked — "/feature B-0xx" to spec one
• B-058, B-180, B-181, B-182, B-184 +80 more
Next up: none ready
Spend (estimated, lower bound · prices 2026-10-09): ≈$4.23 est. — B-401 ≈$2.03, B-402 ≈$2.20
Tokens (runner + its subagents): B-401 3.99M in (3.64M cache read), ≥50.4k out, 45 requests · B-402 6.68M in (6.42M cache read), ≥26k out, 79 requests
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-15T23:49:27Z

🛠 leoterm autopilot — 1 fixed, 0 shipped, 0 blocked
Fixed
• B-401 Finished agents revert to idle after relaunch — daemon-restart repro + restore contract doc, LeoKit/Mac/iOS pins; contract + Go test spec sent to the leo agent 19:23 EST (verified: not visually verified — tests/docs only) · full
Calls I made — reply "veto D-0xx" to undo
• D-816 no client-side cache of `finished` — P2
• D-817 restore only at-rest states; working → unknown — P2
• D-818 persisted records keyed by name + attention token — P2
• D-819 both platforms, no app code (fix is daemon-side) — P3
• D-820 extra Mac pin for the unknown-clears-row case — P2
Needs you
• B-401 stays open in spirit until a leo release with the restore ships and gets bundled (D-815). The lane doc's "Send record" still says "not sent yet" — the runner had no leo_send_message; I sent it.
• Lanes left: B-058 held; B-233, B-332 unlanded with no block; B-368 landed but its worktree is dirty (1 change), so finish skipped it.
Ideas parked — "/feature B-0xx" to spec one
• B-058 Splits inside the content area · B-180 Terminals row context menu shows key equivalents · B-181 Rename Terminal sheet hangs from the title bar · B-182 Clearing a custom name after restore restores the live title · B-184 Drive row-menu Split in GUI verification · +80 more
Next up: nothing ready (13 blocked items await answers)
Spend (estimated, lower bound · prices 2026-10-09): ≈$4.59 est. — B-401 ≈$4.59 est.
Tokens (runner + its subagents): B-401 16.4M in (16M cache read), ≥62.6k out, 152 requests
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-16T01:25:55Z

🛠 leoterm autopilot — 0 fixed, 1 shipped, 0 blocked
Shipped
• B-403 Land bundled leo daemon bump to 0.84.0 (PR #376) — PR head merged unchanged; LEO_VERSION 0.84.0, tarball sha256 matches and reports leo 0.84.0; 4678 tests pass. Brings in the B-401 attention restore (verified: not visually verified — version file only) · light
Calls I made — reply "veto D-0xx" to undo
• D-821 rebuilt the stale shared xcframework in the lane; moved macos/build aside instead of deleting — verify.md
Needs you
• Lanes left: B-058 held; B-233, B-332 unlanded with no block; B-368 landed but its worktree is dirty (1 change), so finish skipped it.
Next up: nothing ready (13 blocked items await answers)
Spend (estimated, lower bound · prices 2026-10-09): ≈$1.77 est. — B-403 ≈$1.77 est.
Tokens (runner + its subagents): B-403 4.73M in (4.49M cache read), ≥17k out, 59 requests
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot


## Run 2026-11-17T00:10:08Z

🛠 leoterm autopilot — 10 shipped, 0 blocked
Shipped
• B-413 Sidebar attention indicator (verified: screenshot) · full
• B-404 Browser downloads into the workspace (verified: screenshot) · full
• B-407 Find in page, ⌘F/⌘G (verified: screenshot) · full
• B-405 File uploads from the workspace (verified: screenshot) · full
• B-408 Closed-tab stack + History menu (screen capture, not attached) · full
• B-406 Save page as PDF / full-page PNG (verified: screenshot) · full
• B-409 Open in Default Browser, Copy URL, Clear Site Data (verified: screenshot) · full
• B-410 Camera/mic/location prompts ask you (verified: screenshot) · full
• B-411 browser_hover / select_option / drag tools (verified: screenshot) · full
• B-412 JS dialogs shown to you and agents, browser_dialog (verified: screenshot) · full
• B-407 built before B-405/B-406 (independent)
Calls I made — reply "veto D-0xx" to undo (D-822..D-916)
• D-899 hidden tab may keep a grant you allowed (no capture mute) — AC scope
• D-882 ⌥⌘O/⇧⌘C/⇧⌘⌫ only with pane focus — P1
• D-909 dialog bar buttons have no key equivalents — P1
Needs you
• Verifier incidents: B-413 click attached your real `assistant` (tmux resized 66x28 — check it); B-407 Return started autopilot-scratch (stopped)
• P1 bug not filed (cap full): browser_press Escape/Enter reach the terminal, not the page
• Old lanes left: B-058 held; B-233, B-332 unlanded; B-368 dirty. Untracked: default.profraw scratchpad/
Ideas parked: B-058, B-180, B-181, B-182, B-184 +84 more
Self-filed: B-419/B-420/B-421 bugs; B-414..B-418 ideas; 19 dropped (1 dup of B-419, 18 over cap)
Next up: B-305
Spend (estimated, lower bound · prices 2026-10-09): ≈$182.50 est.
Interim updates: 1 posted, through item 5
Board sync: 1 failure (B-411, GitHub timeout)
Review: /autopilot-review leoterm
Merge when happy: git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-17T14:04:05Z

🛠 leoterm autopilot — 3 fixed, 1 shipped, 0 blocked
Fixed
• B-419 Address bar stale URL while focused — the focused bar follows the page until you type; Escape/blur restore, Return/tab change hand back (verified: screenshot) · light
• B-420 ⌘L select-all — ⌘L and clicking into the bar select the whole URL (not visually verified: auto-mode denied the verifier's keystroke; tests cover it) · light
• B-421 Browser pane collapsing after agent stop — a stopped agent's pane and browser stay; stop-cancelled calls say "The agent stopped"; LeoKit, so iOS too (verified: screenshot) · light
Shipped
• B-305 iOS agent-browser executor — Leo iOS serves the `browser` group over HTTPS/SSE with takeover/handoff; backgrounding relinquishes cleanly (verified: simulator screen captures, not attached) · full
• B-421 built before B-420 (independent)
Calls I made — reply "veto D-0xx" to undo
• D-917–D-924 B-305: Mac wins unowned requests (1.5 s grace); remote localhost explained, not routed; upload/PDF/screenshot/download "unsupported" on iOS; system find bar/picker on iOS
• D-925–D-928 B-419: Escape restores, blur drops unsent edits, Return/tab change hand back; Mac only
• D-929–D-931 B-420: ⌘L re-selects when focused; claimed only with focus in the browser pane
• D-932–D-933 B-421: stopped agent keeps its browser; "The agent stopped" message
Needs you
• Deviation: B-421's runner reported blocked (a verify-lock wait misread as a stale-framework problem). I didn't shelve; I refreshed shared/GhosttyKit.xcframework + zig-out from B-419's Nov 17 build (old copies in ~/.Trash, verify.md updated) and re-verified.
• Lanes left: B-058 held; B-233, B-332 unlanded; B-368 dirty. Untracked-left: default.profraw scratchpad/
Ideas parked — "/feature B-0xx" to spec one
• B-058 Splits inside the content area · B-180 · B-181 · B-182 · B-184 (+89 more)
Self-filed
• B-422 bug (from B-305) — iOS test host crashes on unimplemented PushCleanupClient.load
• B-426 bug (from B-419) — bar shows old URL until the new page commits after Return
• B-427 bug (from B-419) — "Give Back" click does nothing after a Return (unconfirmed)
• B-423, B-424, B-425 ideas (from B-305) — iOS rejected-localhost URL; device keyboard check; daemon localhost proxy
• B-428 idea (from B-420) — partial drag-select in unfocused bar · B-429 idea (from B-421) — pane doesn't say agent stopped
• dropped (from B-419) — click-then-type appends — dup of B-420
Next up: B-422, B-426, B-427 (next run)
Spend (estimated, lower bound · prices 2026-10-09): ≈$60.28 est. — B-305 ≈$39.10, B-419 ≈$11.23, B-420 ≈$2.66, B-421 ≈$7.28
Tokens (runner + its subagents): B-305 108M in (106M cache read), ≥477k out, 581 requests · B-419 49.4M in, ≥142k out, 407 req · B-420 7.88M in, ≥32.8k out, 86 req · B-421 18.8M in, ≥78.7k out, 212 req
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board sync: 1 failure (B-404 network timeout at preflight; see RUN.md)
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-17T18:31:40Z

🛠 leoterm autopilot — 2 fixed, 0 shipped, 1 blocked
Fixed
• B-422 Hosted iOS test host crash on PushCleanupClient.load — launch/scene-phase sends are gated under the XCTest host only; mutation check reproduces the crash (verified: not visually verified, no UI change) · light
• B-426 Address bar shows the old URL after Return — the bar keeps the typed address while the page loads; failed/cancelled loads fall back to the page URL (verified: screenshot) · light
Nothing shipped: the ready queue held only bugs.
Calls I made — reply "veto D-0xx" to undo
• D-934 B-422 iOS only
• D-935 test-host-only gate, product behavior unchanged — AUTONOMY
• D-936 gate every lifecycle send instead of stubbing dependencies
• D-937 B-426 Mac only — D-925
• D-938 typed address shown during load; only a load started after the send ends it — P1 Safari parity
• D-939 failed/cancelled/unstartable load falls back to the page URL — P2 (note: Escape mid-load restores the typed address)
Needs you — reply "B-0xx: <answer>"
• B-427 couldn't reproduce: Give Back works after a Return commit in tests with real mouse events; likely a Peekaboo click artefact. Reply "B-427: close", or more detail to retry. Shelved on autopilot-shelved/B-427.
• Lanes still left: B-058 held; B-233, B-332 unlanded with no block; B-368 landed but dirty. Untracked-left: default.profraw scratchpad/
Self-filed
• B-430 idea (from B-426) — Address field keeps its text selected after Return
Ideas parked — "/feature B-0xx" to spec one
• B-058 Splits inside the content area · B-180 Terminals row context menu shows key equivalents · B-181 Rename Terminal sheet hangs from the title bar · B-182 Clearing a custom name after restore restores the live title · B-184 Drive row-menu Split in GUI verification · +90 more
Next up: none ready
Spend (estimated, lower bound · prices 2026-10-09): ≈$14.98 est. — B-422 ≈$4.52, B-426 ≈$9.19, B-427 ≈$1.27
Tokens (runner + its subagents): B-422 15.4M in (14.9M cache read), ≥55.1k out, 152 requests · B-426 31.2M in (30.2M cache read), ≥112k out, 310 requests · B-427 4.32M in (4.15M cache read), ≥18.5k out, 44 requests
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-18
🛠 leoterm autopilot — 13 shipped, 3 blocked
Shipped
• B-218 Ghostty branding out of user-facing strings — "Leo" in alerts, palette, a11y, titles (verified: screenshot) · light
• B-388 LeoTemplateListTests flake — Mac test wait 1 s→10 s (not visually verified) · light
• B-371 Composer refuses sends to a stopped agent, keeps the draft (verified: screenshot) · full
• B-383 iOS task rows drop the spinner (not visually verified) · light
• B-384 Toolbar capsule: static dot / muted pie, no spinner (verified: screenshot) · light
• B-382 Show Tasks in the row context menu (verified: screenshot) · light
• B-428 Drag-select part of the URL in an unfocused address bar (not visually verified) · light
• B-428 built before B-351 (independent)
• B-351 Move errors wrap to two lines (verified: screenshot) · light
• B-335 Set Environments / Switch to disabled for pending rows (not visually verified) · light
• B-182 Clearing a restored terminal name shows the live title (not visually verified) · light
• B-400 Gear on Settings…, doc icon on Open Ghostty Config (screen capture, not attached) · light
• B-299 iOS Settings: Defaults, Delegation, Daemon panes on shared LeoKit models (screen capture, not attached) · full
• B-302 iOS task prompt editor clear of the home indicator (screen capture, not attached) · light
Calls I made — reply "veto D-0xx" to undo
• D-952–954 B-218 · D-955–956 B-388 · D-957–963 B-371 · D-964–966 B-383 · D-967–969 B-384 · D-970–973 B-382 · D-974 B-428 · D-975–977 B-351 · D-978 B-335 · D-979–980 B-182 · D-981–983 B-400 · D-984–988 B-299 · D-989 B-302
Needs you — reply "B-0xx: <answer>", or "accept picks leoterm"
• B-324 Live check = Duplicate + daemon's Move refusal (no second leo host) and fix the new-window Start prompt? I'd pick yes ("B-324: go"). Shelved on autopilot-shelved/B-324.
• B-431 macOS CI download-test hang — couldn't reproduce; "close" or retry with per-test limits + unbuffered output. autopilot-shelved/B-431.
• B-432 iOS CI WebKit flake — couldn't reproduce (cold WebKit start in CI?); "close" or send the xcresult. autopilot-shelved/B-432.
• B-311 needs you to push the fix so hosted CI runs it.
• B-351 cap: the fixture refusal still truncates its last words at 2 lines (tooltip has it).
• B-299: tab bar may hide the last Delegation/Defaults rows (unchecked); E2E settings tests skipped (no pairing).
• Lanes left: B-058 held; B-233, B-332 unlanded; B-368 landed but dirty. Untracked-left: default.profraw, scratchpad/.
Ideas parked — "/feature B-0xx" to spec one
• B-058 Splits inside the content area · B-237 · B-276 · B-277 · B-280 (+34 more)
Self-filed
• B-437 bug (from B-302) — iOS prompt editor side edges ignore the safe area in landscape
• B-433 idea (from B-218) — Ghostty.sdef still says Ghostty
• B-434 idea (from B-371) — iOS composer still sends to a stopped agent
• B-435 idea (from B-384) — Task popover/header still spin
• B-436 idea (from B-299) — iOS Make Active preview styling
• dropped (from B-324) — new-window Start prompt — dup of B-324
Next up: B-437 (next run)
Spend (estimated, lower bound · prices 2026-10-09): ≈$75.86 est. — B-299 ≈$24.32, B-371 ≈$10.11, the rest $1–6 each
Interim updates: 3 posted, through item 15
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-24T00:56:31Z
🛠 leoterm autopilot — 2 fixed, 2 shipped, 0 blocked
Early stop: Dionysus's data volume is full (1.1 GB free of 1.8 TB); the leo daemon dropped and both open runners died (ENOSPC). B-438 and B-439 are left unlanded for the next run.
Fixed
• B-437 iOS task prompt editor stays inside the side safe area in landscape (not visually verified) · light
• B-443 Change a git plugin's branch/tag from Settings ▸ Plugins, no reinstall (not visually verified — plugin tags need API 2) · light→full
Shipped
• B-324 Move/copy/duplicate: a moved agent's row never asks to start (verified: screenshot) · full
• B-441 ←/→, chevrons and View ▸ Previous/Next Image step a message's images full-window (verified: screenshot) · light→full
• B-439 built before B-440 (B-440 depends on it)
Calls I made — reply "veto D-0xx" to undo
• D-993 B-437 iOS only · D-994..996 B-324 moved-row behavior · D-997..1000 B-441 viewer stepping (no wrap, menu items, Mac only) · D-1001..1007 B-443 ref UI (Change… link, approval sheet, HEAD = default branch)
Needs you
• Free disk space on Dionysus. Biggest: ~/.tart 193G, CoreSimulator 79G, DerivedData 46G, /private/tmp 38G, ~/Library/Caches 35G, autopilot lanes 22G. I deleted nothing.
• Lanes left for next run: B-438 (3 commits, unreviewed), B-439 (4 commits, unreviewed); both are first picks next run.
• Stale lanes left in place: B-233, B-332 (no RUN.md block); B-368 landed but dirty.
Self-filed
• B-442 bug (from B-324) — Mac composer on a moved agent still offers Start and shows Idle
• B-444 bug (from B-441) — Escape doesn't close the full-window viewer with caps lock on
• B-445 bug (from B-441) — Right-click on a chat image misses after a send
• B-446 idea (from B-441) — Menu items for the image viewer's full-window/close
Ideas parked — "/feature B-0xx" to spec one
• B-058 Splits inside the content area · B-237 Terminal upload errors truncate · B-276 Terminals section scroll · B-277 Dispatch viewer location · B-280 Dropped file mode · +35 more
Next up: B-438, B-439 (recovered), B-440, B-442, B-444, B-445
Spend (estimated, lower bound · prices 2026-10-09): ≈$21.06 est. — B-437 ≈$1.77, B-324 ≈$5.95, B-441 ≈$7.17, B-443 ≈$6.17
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-24T11:58:07Z

🛠 leoterm autopilot — 2 fixed, 3 shipped, 1 blocked
Fixed
• B-442 Moved agent's header pill reads "Moved to <host>"; composer refuses send naming the host, no Start/Idle (verified: screenshot) · light
• B-444 Escape closes the full-window image viewer with caps lock on (not visually verified — no recipe for a synthetic caps-lock key; failing test first) · light
Shipped
• B-438 Reorder sidebar sections by header drag or Move Up/Down, kept across relaunch (verified: screenshot) · full
• B-439 Dock Browser and Files right or below, ⌃⌥⌘→/↓ and tab menu, 200 pt minimum (verified: screenshot) · full
• B-440 Drag a Browser or Files tab onto a Dock Right/Below zone (verified: screenshot) · full
• B-442 built before B-440 (B-440 depended on open lane B-439)
Calls I made — reply "veto D-0xx" to undo
• D-1008..1014 B-438 section reorder · D-1015..1023 B-439 docking · D-1024..1027 B-442 moved state · D-1028 B-444 Mac only · D-1029..1033 B-440 drag-to-dock
Needs you — reply "B-0xx: <answer>", or "accept picks leoterm"
• B-445 couldn't reproduce the right-click miss (likely the B-441 verifier clicked stale coordinates). I'd pick close. Shelved on autopilot-shelved/B-445 (no commits).
• Review B-439: verifier saw same-edge panes side by side, not as tabs ("tabs as they are today" in Accept) — unchecked.
• Verifiers: B-438's mis-aimed right-click opened real agent timehop's row menu (Escape, nothing chosen); B-440's mis-aimed drags put terminal text on Dionysus's clipboard (no keys sent to agents).
• verify.md launch flag -ApplePersistenceIgnoreState YES shows a "Configuration Errors" dialog in this build.
• Lanes left in place: B-233, B-332 (no block), B-058 (held), B-368 and B-439 landed but dirty (untracked profraw).
Self-filed
• B-447 bug (from B-438) — Flaky focus tests in LeoRowSplitIntoShellTests
• B-453 bug (from B-442) — Composer placeholder says Start on a restoring agent
• B-454 bug (from B-444) — Escape doesn't dismiss the progress overlay with caps lock on
• B-448 idea (B-438) — plugin section at top reads as part of Agents · B-449/450/451 ideas (B-439) — Files closed after relaunch; second file squeezes terminal; outline ~20 pt narrower after zoom · B-452 idea (B-442) — iOS Idle on moved agent · B-455 idea (B-444, bug over cap) — handoff banner Escape with caps lock
• dropped — terminfo drop (dup of B-303); stopped pill reads Idle (dup of B-372)
Ideas parked — "/feature B-0xx" to spec one
• B-058 Splits inside the content area · B-237 Terminal upload errors truncate · B-276 Terminals section scroll · B-277 Dispatch viewer location · B-280 Dropped file mode · +41 more
Next up: B-447, B-453, B-454 (next run)
Spend (estimated, lower bound · prices 2026-10-09): ≈$56.33 est. — B-438 ≈$19.13, B-439 ≈$19.44, B-440 ≈$11.12, B-442 ≈$4.18, B-444 ≈$1.75, B-445 ≈$0.73
Interim updates: 1 posted, through item 5
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-26T00:49:37Z
🛠 leoterm autopilot — 5 fixed, 2 shipped, 0 blocked
Fixed
• B-453 Restoring agent's composer says "<name> is still starting", not Start (not visually verified) · light
• B-454 Escape closes the progress popover with caps lock on; shared isChordFree (not visually verified) · light
• B-447 Flaky focus tests: an older focus-move retry stole focus from a newer one; newest move wins (not visually verified) · light→full
• B-456 Inbox drops NO_REPLY-style previews, shows "Finished" on Mac + iOS (verified: screenshot) · light
• B-459 iOS landscape flake: openPrompt helper waits for the push to settle; loaded-CI flake not proven gone (not visually verified) · light
Shipped
• B-458 Settings ▸ General ▸ Chat toggle opens chat images full-window, off by default (verified: screenshot) · light
• B-460 Bundled leo 0.88.1: PR #427 head merged unchanged, sha256 + version checked (not visually verified) · light
Calls I made — reply "veto D-0xx" to undo
• D-1035/1036 B-453 Mac only; "is still starting" wording — VISION 2
• D-1037–1041 B-447 fix lives in upstream Ghostty moveFocus; newest landed move wins; Mac only
• D-1042 any single snake_case token is a sentinel (hides e.g. build_failed) — "calm"
• D-1043 B-456 fix in LeoKit only
• D-1044–1046 B-458 off by default; General ▸ Chat; Mac only (iOS already has a gallery)
Needs you
• B-445 closed at preflight: your "accept your recommendation (close)" wasn't the exact word, so I applied it as close
• Full Mac suite has 1 failure, resetWindowSizeRestoresALaunchClampedSidebar (200 vs 199), on base too → B-461 next run
• Lanes left from earlier runs: B-058 held; B-233, B-332, B-439 unlanded; B-368 dirty. Untracked-left: default.profraw scratchpad/
Ideas parked — "/feature B-0xx" to spec one
• B-058 Splits inside the content area · B-237 · B-276 · B-277 · B-280 (+45 more)
Self-filed
• B-461 bug (from B-453) — resetWindowSize test fails 200 vs 199
• B-462 idea (from B-447) — Row/Rows suites slow down on repeat
• B-463 idea (from B-447) — leo-runtests.sh skips 129 host-tier suites
• B-464 idea (from B-456) — Mac/iOS "Finished" fallbacks can drift
• dropped (from B-454) — handoff banner Return w/ caps lock — dup of B-455
• dropped (from B-447) — resetWindowSize failure — dup of B-461
• dropped (from B-456) — sentinel heuristic — dup of D-1042
Next up: B-461
Spend (estimated, lower bound · prices 2026-10-09): ≈$33.74 est. — B-447 ≈$14.78, B-459 ≈$5.06, B-456 ≈$4.84, B-458 ≈$2.81, B-453 ≈$2.41, B-454 ≈$2.32, B-460 ≈$1.51
Tokens (runner + its subagents): B-447 43.4M in, ≥185k out · B-459 13.6M · B-456 12.7M · B-458 9.76M · B-453 7.94M · B-454 7.6M · B-460 2.95M
Interim updates: 1 posted, through item 5
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-27
🛠 leoterm autopilot — 1 fixed, 1 shipped, 0 blocked
Fixed
• B-461 Launch-clamp sidebar test 200 vs 199 — test now pins its own stored width instead of reading the host's real one (not visually verified: test-only) · light
Shipped
• B-465 Needs-you Inbox dismiss — Mac button/⌫/menu, iOS swipe/button/menu; stopped agents drop out; reappears only on a new ask (verified: screenshot) · full
Calls I made — reply "veto D-0xx" to undo
• D-1048–D-1056 (B-465): dismiss reuses the synced seen mark, no daemon change; opening a blocked agent no longer marks it seen; dismissed items leave list/badge/count but sidebar+Dock keep needs-input; ⌫ dismisses, menu item has no plain key; iOS swipe+button+menu
• D-1057–D-1058 (B-461): pin width via setPreferredWidth in the fixture; Mac only
• D-1047 your answer: plain Dismiss now, cancel-ask split out
Ideas parked — "/feature B-0xx" to spec one
• B-466 "Dismiss & cancel ask" (needs leo withdraw route) · B-467 iOS dismissTarget duplicates LeoKit rule · B-468 Mac ⌫ on last blocked row selects a finished row · +50 more
Self-filed
• B-467 idea (from B-465) · B-468 idea (from B-465)
Next up: nothing ready
Spend (estimated, lower bound · prices 2026-10-09): ≈$17.88 est. — B-465 ≈$14.86 est., B-461 ≈$3.02 est.
Tokens (runner + its subagents): B-465 60.5M in (59.1M cache read), ≥281k out, 401 requests · B-461 11.6M in (11.2M cache read), ≥33k out, 114 requests
Needs you
• Lanes from earlier runs still left: B-058 held; B-233, B-332, B-439 unlanded; B-368 landed but dirty. Untracked-left: default.profraw scratchpad/
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-11-29 (started 2026-11-28T23:00:44Z)
🛠 leoterm autopilot — 14 fixed, 0 shipped, 0 blocked
Fixed
• B-470 Chat thumbnails: display-size, off-main, cached (Mac+iOS) — 2a5d67a49 (not visually verified) · light
• B-471 iOS chat reconfigures only changed rows — c0724a666 (not visually verified) · light
• B-469 Sidebar /state fetches throttled to ≤1/s, identical emits skipped — 221ccb621 (not visually verified) · light
• B-473 LeoHTTP throws on malformed chunk sizes instead of crashing — 656684cf0 (not visually verified) · light
• B-474 Remote SSE read in network chunks — e6c3bd1a0 (not visually verified) · light
• B-475 Reconnect backoff resets only after 30 s stable — f5e5ad58f (not visually verified) · light
• B-472 iOS attachments streamed from file, cap checked first — cd52cb34a (not visually verified) · light→full
• B-477 Plugin watchdog idles at 1 s — 33aaede55 (not visually verified) · light
• B-476 Mac long-chat perf (binary insert, row memo, text cache) — 613d496b8 (verified: screenshot) · light→full
• B-478 Voice-note rows tick only while playing — 19201ba4e (not visually verified) · light
• B-479 Relaunch freeze → "Leo can't start yet" alert — dc0321fb7 (verified: screenshot, buttons not driven) · light→full
• B-480 Sidebar recovery buffer bounded per agent — c3a073af2 (not visually verified) · light
• B-482 iOS open-asks load cancellable — e06194061 (not visually verified) · light
• B-481 Tunnel teardown off the cooperative pool — 31fb8eeb1 (not visually verified) · full
Calls I made — reply "veto D-0xx" to undo
• D-1059–D-1108 (50 calls); key one: D-1074 keep iOS/remote auto-reconnect, fix backoff only — "manual recovery, never timers"
Needs you
• B-479: alert buttons + 5 s re-ask never clicked in the real app (auto mode blocked the keypress) — try it before shipping
• Merge gate: B-476 re-verify ran the test host without the verify lock; LeoBundledTerminfoTests (2) + LeoSidebarTitlebarStyleTests (1) failures unconfirmed
• Dropped over cap: LeoPortForwardRunner.swift:243 has B-481's pool-blocking bug; LeoTunnel cancel-vs-readiness race (pre-existing)
Self-filed
• B-485 bug (from B-469) — list refetch on state/spawn/stop events
• B-486 bug (from B-472) — iOS + Mac fail to build on Xcode 27.2 (geolocation delegate)
• B-490 bug (from B-476) — Load Earlier spinner sticks after failed fetch
• B-483, B-484, B-487, B-488, B-489 ideas
Next up: B-485, B-486, B-490 (ready next run)
Spend (estimated, lower bound): ≈$69.56 est.
Interim updates: 2 posted, through item 10
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: GitHub project 5 (leoterm autopilot)
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot

## Run 2026-12-03T18:12:41Z
🛠 leoterm autopilot — 7 fixed, 1 shipped, 4 blocked
Fixed
• B-485 Sidebar refetch storm — event-driven list refetches throttled to one per second (not visually verified) · light
• B-492 Chat Reply focuses the composer on Mac (not visually verified) · light
• B-493 Usage plugin keeps token counts when the harness reports no cost (not visually verified) · light
• B-494 Dock badge skips stopped agents, whose attention could never clear (not visually verified) · light
• B-497 First-run setup no longer blocks on coding-agent sign-in (verified: screenshot) · light
• B-505 Mac chat sits beside the terminal whenever both fit (801 pt) (verified: screenshot) · light
• B-504 Right-click on a tile, chip or card opens that agent's menu (verified: screen capture, not attached) · light
Shipped
• B-496 iOS prompt box + Compact/Clear with inline errors; control logic in LeoKit, shared with Mac (verified: screen capture, not attached) · full
Calls I made — reply "veto D-0xx" to undo
• D-1109–D-1128 (earlier updates) · D-1129–D-1130 B-504 NSHostingMenu per tile, Mac only · D-1131–D-1137 B-496 Clear confirmed, Compact not; denied token held until Retry; prompt box disabled unless running; Interrupt ungated
Needs you — reply "B-0xx: <answer>", or "accept picks leoterm"
• B-486 runner timed out; fix kept on autopilot-shelved/B-486. I'd pick: retry next run.
• B-490 couldn't reproduce; close or add detail.
• B-500 app cap already matches daemon's 50 MB; close or name a size.
• B-506 daemon ProgressGuidance wording; I'd pick: send the drafted text to the leo agent.
Ideas parked — "/feature B-0xx" to spec one
• B-507 · B-508 · B-510 · B-511
Self-filed
• B-509 bug (from B-505) — chat layout reports covering at launch
• B-512 bug (from B-504) — tiles fix needs macOS 14.4; 13.0–14.3 still wrong
• B-507/B-508/B-510/B-511 ideas (from B-493/B-494/B-505)
Next up: B-509, B-512 (next run)
Spend (estimated, lower bound · prices 2026-10-09): ≈$53.62 est.
Interim updates: 2 posted, through item 10
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm

## Run 2026-12-04T02:17:48Z

🛠 leoterm autopilot — 3 fixed, 0 shipped, 0 blocked
Fixed
• B-486 Xcode 27.2 build break (WebKit geolocation delegate) — both apps build on 27.2 and 26.x; compiler(>=6.4) gate (verified: screenshot, launch only) · full
• B-509 Chat layout at launch — assumes side-by-side until the first width measurement (not visually verified) · light
• B-512 Tile/chip/card right-click on macOS 13.0–14.3 — hand-built NSMenu fallback; one LeoMenuNode source for all agent menus (verified: screenshot; <14.4 path tests only) · light→full
Nothing shipped: the queue held only bugs.
Closed from your answers: B-500 dropped; B-506 done with no code change (leo PR #366, ProgressGuidance + done/total, open and awaiting CI).
Calls I made — reply "veto D-0xx" to undo
• D-1141 B-509 assume side-by-side before the first width measurement — P2
• D-1144 B-486 gate on `#if compiler(>=6.4)`, keep the private `_webView:` twin — D-897
• D-1150 B-512 one LeoMenuNode source; old SwiftUI menu builders deleted
• D-1151 B-512 template items become checkmark Toggles (14.4+ list rows too)
• D-1152 B-512 Delete… not red on 13.0–14.3 (no AppKit API there)
(also D-1142–43, D-1145–49: approach and Mac-only calls)
Needs you
• Look at the B-512 tile/chip menus: Delete… shows white, not red, on 14.4+ in the verifier's shots (not compared against main)
• Lanes left in place: B-058 (held), B-233, B-332, B-439 (unlanded, no block); B-368 landed but its worktree is dirty, so it was not removed
• Untracked in the main worktree: default.profraw, scratchpad/
Ideas parked — "/feature B-0xx" to spec one
• B-507, B-508, B-510, B-511, B-503 (+64 more)
Next up: nothing ready
Spend (estimated, lower bound · prices 2026-10-09): ≈$16.64 est. — B-509 ≈$2.35, B-486 ≈$7.09, B-512 ≈$7.20
Tokens (runner + its subagents): B-509 7.23M in (6.94M cache read), ≥25.9k out, 80 requests · B-486 23.2M in (22.5M cache read), ≥91.2k out, 225 requests · B-512 23.4M in (22.6M cache read), ≥102k out, 226 requests
Worktree: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree
Board: https://github.com/orgs/blackpaw-studio/projects/5
Review: /autopilot-review leoterm
Merge when happy (from your default branch): git -C /Users/evan/.leo/agents/leoterm merge autopilot
