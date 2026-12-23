# Backlog

Ranked. Statuses: `ready`, `ready (next run)`, `blocked`, `deferred`, `done`, `idea`, `dropped`.
Source roadmap: `docs/leo/roadmap.md` on `main` (not edited by autopilot).

## B-413 · Sidebar shows when an off-screen agent needs you   [done]
Issue: #380
Why: An agent needing attention, erroring, or with an unread chat badge can sit scrolled out of the sidebar's view and go unnoticed. P2 Calm, attention-driven: "needs you" must always be noticeable.
Accept: when a row with needs-input, errored, or an unread chat badge is scrolled above or below the visible sidebar area, an indicator appears at that edge (top or bottom), and the two directions show independently (tested); clicking the indicator scrolls to the nearest such row, and VoiceOver can reach it (tested); the indicator disappears once the row scrolls into view or its state clears, and it never shows for working, finished or idle rows (tested); screenshots from the isolated debug build of top and bottom indicators, using autopilot-scratch only
Out: Dock and notification changes; collapsed sidebar sections; the iOS app (Mac only, since iOS has the needs-you inbox)
Source: owner (/feature, 2026-11-16)
Inbox: 20261117T000842166210Z-f9850bf9#1
Done: 57694ff39 21ec5304b (4825 tests; landed dd5910e72). Decisions D-822..D-831.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-413-1.png
Reviewed: accepted 2026-11-17 — dd5910e7275c

## B-404 · Agent browser downloads land in the agent's workspace   [done]
Issue: #381
Why: Milestone 1 (Files through Leo); P3 Local = remote, P4 Everything through Leo. Today a download goes nowhere useful for a remote agent.
Accept: A download started by you or an agent (WKDownload) is written to `downloads/` in that agent's workspace through the file backend, local and SFTP (tested both); a name clash gets a numbered name, never an overwrite (tested); a failed or lost-connection download is shown plainly and leaves no partial file (tested); the agent can list finished downloads with their workspace paths via a LeoKit browser tool; screenshot of a finished download from the isolated debug build
Out: Download manager window; resuming downloads; choosing a different folder. Both platforms: tool in LeoKit, Mac UI now, iOS with B-305.
Source: owner (milestone "Agent Browser, for real", 2026-11-16)
Done: 366b7c95a 13fe98425 cab873156 c71cdb762 56253d4e1 084a4b586 fb7765301 512cc89ce a11e8b850 (LeoKit 1755 + Mac 4844 tests; landed 88a18c9fb). Decisions D-832..D-841.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-404-2.png
Reviewed: accepted 2026-11-17 — 88a18c9fb629

## B-405 · Agent browser file uploads from the agent's workspace   [done]
Issue: #382
Why: Milestone 1 + 3. A page's file input should pick from where the agent's files live, not the Mac's disk.
Accept: A page's `<input type=file>` opens a picker rooted at the agent's workspace (local and SFTP, tested both) with Finder files as a secondary choice; an agent can set a file input from workspace paths via a new browser tool (multiple files when the input allows; missing path is a clear error, tested); screenshot of the picker from the isolated debug build
Out: Drag-and-drop upload onto the page; directory uploads. Both platforms: tool in LeoKit, Mac picker now.
Source: owner (milestone "Agent Browser, for real", 2026-11-16)
Done: 7c59a30c0 f71a7cab5 f2f359424 cbd7623e4 340397e04 c17d54bed 76a1d3962 (4907 tests; landed 9cf0c4069). Decisions D-851..D-859.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-405-1.png
Reviewed: accepted 2026-11-17 — 9cf0c406997c

## B-406 · Save a browser page as PDF or full-page screenshot into the workspace   [done]
Issue: #383
Why: Milestone 1. Lets you and agents keep a page (receipts, docs, rendered UI) next to the work.
Accept: File ▸ Save Page as PDF… and Save Full-Page Screenshot… write into the agent's workspace (local and SFTP, tested); `browser_screenshot` gains a full-page option and both can target a workspace path; no silent overwrite (tested); screenshot of the menu and a saved file in the workspace browser
Out: Printing to a printer; web archives. Both platforms: tool in LeoKit, Mac menu now.
Source: owner (milestone "Agent Browser, for real", 2026-11-16)
Done: 4700533e3 5811a2892 1b238241d ddffab505 2a0a0914b 6f356bbd8 c8405bd39 (4950 tests; landed aecf8c1ca). Decisions D-869..D-881.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-406-4.png
Reviewed: accepted 2026-11-17 — aecf8c1ca676

## B-407 · Find in page in the agent browser (⌘F, ⌘G, ⌘⇧G)   [done]
Issue: #384
Why: Milestone 2 (Everyday browsing); P1 keyboard-first.
Accept: ⌘F in a focused browser pane shows a HIG find bar that highlights matches with a count; ⌘G/⌘⇧G step through them; Esc closes it; Edit ▸ Find items match; ⌘F still finds in the terminal or editor when those are focused (tested); screenshot from the isolated debug build
Out: Regex/case options. Mac only (iOS later with B-305 UI).
Source: owner (milestone "Agent Browser, for real", 2026-11-16)
Done: c30891669 c8d1164aa bd5aac2b3 691561f32 408f62fe3 9a4c38661 (4887 tests; landed 290801942). Decisions D-842..D-850.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-407-17.png
Reviewed: accepted 2026-11-17 — 290801942be8

## B-408 · Reopen closed tab and back/forward history menus in the agent browser   [done]
Issue: #385
Why: Milestone 2. Closing an agent's tab by accident shouldn't lose it.
Accept: ⌘⇧T reopens the most recently closed browser tab for that agent with its URL (per agent, tested); long-press or right-click on Back/Forward shows that tab's history and jumps to an entry (tested); History menu items exist; screenshot of the history menu
Out: Persistent history across app restarts; a global history window. Mac only.
Source: owner (milestone "Agent Browser, for real", 2026-11-16)
Done: 4eb1b7a61 e583db40a d1d21bef9 5ad646332 (4932 tests; landed 346db3e91). Decisions D-860..D-868.
Verified: not visually verified — screen captures only (B-408-1..6, screen), no window shot
Reviewed: accepted 2026-11-17 — 346db3e91603

## B-409 · Open in Default Browser, Copy URL, and per-agent Clear Site Data   [done]
Issue: #386
Why: Milestone 2. Escape hatch to Safari/Chrome when a site misbehaves, and a reset when an agent's cookies go bad.
Accept: Browser pane menu and Browser ▸ menu offer Open in Default Browser (⌘⇧O-style shortcut, decide and log), Copy URL, and Clear Site Data for This Agent… which asks first and then empties only that agent's data store (tested: other agents' cookies survive); remote-localhost URLs open via the forwarded port or explain why they can't; screenshot of the menu
Out: Per-site data management UI. Mac only.
Source: owner (milestone "Agent Browser, for real", 2026-11-16)
Done: af07a367d 59dc7311a c1b389c48 e3b9744fb a4af0d86c eda4cb7ae (4972 Mac tests, swiftlint clean; landed 860cdc74f). Decisions D-882..D-889.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-409-7.png
Reviewed: accepted 2026-11-17 — 860cdc74f982

## B-410 · Camera, microphone and location prompts in the agent browser   [done]
Issue: #387
Why: Milestone 2. Pages that ask for media or location should ask you, never an agent.
Accept: WKUIDelegate media-capture and geolocation requests show a Mac prompt naming the agent and site; the answer lasts for that tab's session; agents cannot grant permissions and get a clear error/state if a page is waiting on one (tested); deny is the default when the pane isn't visible (tested); screenshot of the prompt
Out: Persisted per-site permissions; screen sharing. Mac only.
Source: owner (milestone "Agent Browser, for real", 2026-11-16)
Done: 931400cc2 47a9d3dab 27af451fa cf33195e8 5f68ac1c0 (4998 Mac tests, swiftlint clean; landed 8017ffba3). Decisions D-890..D-900.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-410-1.png
Reviewed: accepted 2026-11-17 — 8017ffba3146

## B-411 · Agent browser tools: hover, select option, drag   [done]
Issue: #388
Why: Milestone 3 (Agent tool parity) — the common Playwright actions agents still miss.
Accept: New `browser_hover`, `browser_select_option` (by value or label, multi-select) and `browser_drag` (element to element) tools in LeoKit, addressed the same way as `browser_click` (snapshot refs); each dispatches real-looking events (tested against fixture pages); errors for stale/missing refs match existing tools; descriptions follow the B-307 wording
Out: Coordinate-based mouse paths; keyboard chords beyond `browser_press`. Both platforms via LeoKit.
Source: owner (milestone "Agent Browser, for real", 2026-11-16)
Done: f0f3e75cc 488f0e8e3 5e81f50a2 (LeoKit 1830 + Mac 5009 tests, swiftlint clean; landed f0f75a9f3). Decisions D-901..D-907.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-411-2.png
Reviewed: accepted 2026-11-17 — f0f75a9f3ce4

## B-412 · Agents see and answer JavaScript dialogs in the agent browser   [done]
Issue: #389
Why: Milestone 3. An alert/confirm/prompt currently blocks or is answered for the agent invisibly.
Accept: A pending alert/confirm/prompt shows in the pane for you and is reported in the next tool result for the agent; a new `browser_dialog` tool accepts/dismisses with optional prompt text (tested); whoever answers first wins and the other side sees it was handled (tested); beforeunload dialogs are covered; screenshot of a pending dialog
Out: Auth (HTTP basic) dialogs. Both platforms: logic in LeoKit, Mac UI now.
Source: owner (milestone "Agent Browser, for real", 2026-11-16)
Done: e25ba26c4 adbf40534 43b11c316 f726d8f8f a1b40c2f2 370570572 (5027 Mac tests, swiftlint clean; landed 091fca205). Decisions D-908..D-916.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-412-1.png
Reviewed: accepted 2026-11-17 — 091fca205343

## B-067 · Terminals row scrolls into view when created or selected   [done]
Issue: #71
Why: the section sits under a long agent list (~40 agents); a new or selected Terminals row stays off-screen — seen in B-057 verify
Accept: creating or selecting a Terminals row scrolls it into view; test
Source: autopilot polish (B-057)
Done: c905bd4c9 f8135ef58 (1715 tests). A created or selected Terminals row scrolls fully into view, also after the filter clears; retitles and refreshes never scroll. Decisions D-129, D-130.

## B-068 · Tell same-directory shells apart   [done]
Issue: #72
Why: two shells in the same directory both read "~" in the Terminals section
Accept: rows for shells with identical titles get a distinguishing suffix (tty or index); test
Source: autopilot polish (B-057)
Done: 59b259e37 677060e4f (1724 tests). Same-titled Terminals rows read "~", "~ (2)", "~ (3)"; closing an older one renumbers later ones. Decisions D-131..D-133.

## B-069 · Start screen: New Terminal button   [done]
Issue: #73
Why: the start screen says "open a plain shell" but offers no New Terminal button (principle 1: visible action)
Accept: start screen has a New Terminal button doing exactly ⌘T; test + screenshot
Source: autopilot polish (B-057)
Done: 7ba7c4400 (1727 tests). A bordered New Terminal button (⌘T tooltip) sits beside Choose Agent… on the start screen and creates a Terminals row in that window. Decisions D-134..D-137.

## B-070 · Window title after the last shell closes   [done]
Issue: #74
Why: after the last Terminals row closes the window title is just the ghost icon, without "Ghostty"
Accept: window title reads the normal start title; test
Source: autopilot polish (B-057)
Done: 01fb138dd (1730 tests). After the last shell closes the window reads "👻 Ghostty", like a fresh window; a Change Window Title… override survives. Decisions D-138, D-139.

## B-084 · Sidebar width isn't remembered between launches   [done]
Issue: #88
Type: bug
Report: the sidebar width is not remembered between launches
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: Evan (/issue, 2026-09-29)
Inbox: 20260929T222627147110Z-2d6d1eb8#1
Done: 14a220074 1f5142c27. (1740 tests). The sidebar width is stored in leo.sidebarWidth and restored at launch without being overwritten. Decisions D-144..D-146.

## B-085 · Window doesn't always appear on launch   [done]
Issue: #89
Type: bug
Report: on launch the window doesnt always appear
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: Evan (/issue, 2026-09-29)
Inbox: 20260929T222806706604Z-d192c093#1
Done: 976d04bdd e9704ec97 9294a360a d864e17ef 770af2035 25766f135 cf5835310 3bf796b62 06d53d284 d313bbcca bfb1f4642. (1787 tests). The first window opens at launch even without activation; tiny saved frames are neither saved nor restored; an untouched launch window gives way to a requested one. Decisions D-147..D-154.

## B-086 · Window shrinks to a tiny size on first agent attach after launch   [done]
Issue: #90
Type: bug
Report: when attaching to the first agent after launching, the app window shrinks to a tiny size
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: Evan (/issue, 2026-09-29)
Inbox: 20260929T222831661985Z-ec1de91b#1
Done: 3c3189960 c8fa29411 528d63ebe. (1787 tests). A window already on screen keeps its frame on its first agent attach; window-width/window-height size only a window filled before it shows. Decisions D-155..D-158.

## B-071 · Bug — ⌘Z of a split close after a row switch can silently kill a busy hidden row's shell   [done]
Issue: #75
Why: B-057 concurrency review (MEDIUM, dismissed as pre-existing): ⌘D, ⌘W the split, switch rows, ⌘Z within 5 s replays the old tree, bypassing retire/kept. Suggested fix: undoManager.removeAllActions(withTarget:) in leoReplaceContent/leoShowStartScreen. Also: a keyboard-selected but not shown hidden row that exits leaves the selection nil (LOW)
Accept: a failing test reproduces the undo-replay kill; it passes after the fix; selection falls back to what's shown; nothing else regresses
Source: autopilot polish (B-057)
Done: 3c11d58f5 554d32298 73ccd5035 c32e920d8 1c7b13222 c9ce67411 bc8aae9f1 (1737 tests). After a content swap or the start screen ⌘Z no longer replays the old tree; a selected row that closes hands the selection to what's shown. Decisions D-140..D-143.

## B-072 · Test infra: runtests.sh crashes the test host (libghostty env pointer vs setenv)   [done]
Issue: #76
Why: canonical scratchpad/runtests.sh crashes at LeoLivePoolIntegrationTests/switchingBackShowsTheSameSurfaceInstance (libghostty holds a pointer into environ; later FAKE_SSH_* setenv invalidates it), also on baseline; B-057 used a wrapper presetting LANG, __CF_USER_TEXT_ENCODING, __LLVM_PROFILE_RT_INIT_ONCE. Also lengthen aNewShellIsASelectedRowTitledByItsTerminal's eventually timeout (flaky under load)
Accept: the canonical suite runs green without the wrapper (fix the setenv use or copy env for libghostty); flaky timeout lengthened; verify.md updated
Note: B-068 moved aNewShellIsASelectedRowTitledByItsTerminal to a /bin/cat stand-in (the flake's cause was a login shell's prompt retitle), so the timeout part may already be moot.
Source: autopilot polish (B-057)
Done: a88c3c1b2 3631ebc4b 96c0589bc 508100cd3 2463458fd 0f9f87938. (1788 tests, no wrapper). libghostty's syncEnviron keeps its own copy of the environment, so a later setenv can't free it under a new surface; the canonical runner is green without the env wrapper; verify.md updated. Decisions D-159..D-166.

## B-073 · runtests.sh test-host timeout too short under load   [done]
Issue: #77
Why: the 400 s test-host timeout cut off a full run at this host's load (300–950) during B-063 verify
Accept: timeout configurable/raised so a loaded run completes; flake-free rerun
Source: autopilot polish (B-063)
Done: no code change — timeout already configurable via LEO_TEST_TIMEOUT (D-057); autopilot runtests.sh default raised 400→900 s (untracked scratch) and verify.md documents it. Runs since at load were complete (B-072: 1788/1788 twice). Decision D-168.

## B-074 · Sidebar under the traffic lights with macos-titlebar-style=hidden   [done]
Issue: #78
Why: pre-existing: .ignoresSafeArea(.top) (TerminalView.swift:205) puts the whole sidebar under the traffic lights in the hidden titlebar style (seen in B-064)
Accept: with titlebar-style hidden the sidebar header clears the traffic lights; layout test in the real split-view hierarchy; screenshot
Source: autopilot polish (B-064)
Done: 995fab04e 67ee5def8. In the hidden titlebar style the sidebar header sits 14 pt from the top (no empty 52 pt band); other styles unchanged. No style draws the traffic lights over the sidebar. Decisions D-169..D-172.

## B-075 · Search field grabs keyboard focus on launch   [done]
Issue: #79
Why: the sidebar search field shows a focus ring on launch (seen in B-064 verify); a first-party sidebar doesn't take focus from content
Accept: on launch focus goes to the content area, not the search field; test
Source: autopilot polish (B-064)
Done: 6b5dfa44a da808024b. (1793 tests). A new window's focus starts in the content area; the search field no longer takes focus at launch. Decisions D-173..D-175.

## B-076 · Tighten LeoNoTabBarTests' xib ⌘T guard   [done]
Issue: #80
Why: the guard at LeoNoTabBarTests:92-93 can only pass: New Terminal takes ⌘T from the Ghostty config, and an empty `<modifierMask/>` slips past the filter
Accept: the guard fails if any xib item other than New Terminal binds ⌘T (including an empty modifierMask), or its message is reworded to say what it really checks; suite green
Source: autopilot polish (B-066)
Done: 922ba4b00. (1797 tests). The xib guard now fails if any item other than New Terminal binds ⌘T or a bare T; proved red by a mutation. Decisions D-176..D-177.

## B-077 · verify.md: palette is Choose Agent… (⌘O), not File ▸ New Tab   [done]
Issue: #81
Why: verify.md still says "the agent palette opens with File ▸ New Tab"; that menu item is now New Terminal (⌘T), and the palette is Choose Agent… (⌘O)
Accept: verify.md's palette instructions name Choose Agent… (⌘O); the B-057 GUI tip is corrected (AX set-value on the search field changes its text but not the filter; use Agents ▸ Find Agent… plus peekaboo type / press delete, per B-067 verify)
Source: autopilot polish (B-066)
Done: no code change — verify.md edited by the orchestrator (dca59c5f9): palette is Choose Agent… (⌘O); search filter via Find Agent… + type/delete. Decision D-167.

## B-078 · Tests for B-067's calm-scroll claims   [done]
Issue: #82
Why: "a retitle doesn't move the scroll offset" and "re-selecting a row already on screen doesn't scroll" hold only by construction; nothing catches a regression
Accept: tests assert both; reword the misleading doc comment on aNewRowBelowAListedOneIsRevealedWhole's "same turn" case (it passed before the fix)
Source: autopilot polish (B-067)
Done: 125f2a501. (1799 tests). Tests pin that a retitle/refresh doesn't scroll and re-selecting an on-screen row doesn't scroll; each proved red by a mutation; doc comment reworded. Decisions D-178..D-179.

## B-079 · Terminals row label polish (tooltip, trimmed title, test comments)   [done]
Issue: #83
Why: B-068 review polish: hovering the "(2)" suffix shows no tooltip (`.help` sits on the title Text only, LeoTerminalRowView.swift:27); labels group by the trimmed title but show the untrimmed one, so " ~ " shows a stray space (LeoTerminalRowLabel.swift:31,36); the "(B-068)" comments at LeoTerminalRowsIntegrationTests.swift:126,267 wrongly imply B-068 caused the prompt-retitle race
Accept: the tooltip covers the whole row label; displayTitle is trimmed; the comments cite the shell-integration prompt retitle; tests for the first two
Source: autopilot polish (B-068)
Done: 2aa0a78b3. (1801 tests). The Terminals row tooltip covers the whole label including the (2) suffix; displayed titles are trimmed. Decisions D-180..D-181.

## B-080 · Start-screen shortcut hints follow the live keybinds   [done]
Issue: #84
Why: B-069's New Terminal tooltip hardcodes "⌘T", but AppDelegate syncs ⌘T from the user's Ghostty new_tab keybind, so a rebind makes the hint wrong; the menu-item tests look items up by key "t" and would fail on a rebind instead of catching drift
Accept: the start-screen hints are built from the synced menu items (or config.keyboardShortcut(for:)); tests look items up by selector (TerminalController.newTab(_:)); a rebind test shows the hint following
Source: autopilot polish (B-069)
Done: d864297ac. (1811 tests). Start-screen New Terminal and Choose Agent… hints read the live menu shortcuts, so a rebind shows the new key; no shortcut means no hint. Decisions D-182..D-184.

## B-081 · Sidebar scroll and start title after the last shell closes   [done]
Issue: #85
Why: B-070 verify: after the last shell closes, the sidebar stays scrolled to the bottom where the Terminals section was; leoStartTitle is captured once at windowDidLoad (a config `title` reload doesn't reach an open window's start screen; matches upstream) and has no explicit test with a config `title` set
Accept: after the last Terminals row closes the sidebar keeps a sensible scroll position (the selection or the top), calmly; a comment documents leoStartTitle's capture; a test with a config `title` set
Source: autopilot polish (B-070)
Done: 1b7d6fefc, c56e8fdc9. After the last Terminals row closes, the sidebar lands on the selected agent or the top, unanimated; the start screen reads the controller's config title, with a comment and a config-title test Decisions D-185..D-189.

## B-082 · Bug — closing a row's original pane beside a split orphans the other pane   [done]
Issue: #86
Why: B-071 verify (shot B-071-9): File ▸ Close on the row's original pane while a split is open drops the row but leaves the other pane on screen with no row, and the next New Terminal kills that orphaned shell without asking (breaks principles 2 and 6). Pre-existing; related to D-117 and B-058
Accept: a failing test reproduces it; after the fix the remaining pane stays reachable from a row (or asks before it is replaced); nothing else regresses
Source: autopilot polish (B-071)
Done: b3e29e2c4, b818ba40a, 4d41627b1. Closing a row's pane beside a split hands the row on to the surviving plain shell (still selected), so it stays reachable and New Terminal no longer kills it Decisions D-190..D-195.

## B-083 · B-071 test and undo-manager polish   [done]
Issue: #87
Why: B-071 review polish: EditorCloseTests:91-93 doc says "S exits" but the test closes S; LeoContentSwapIntegrationTests.swift:126 calls undo() on the shared manager without leoRemoveActionsTestsCanReplay; RowsIntegrationTests:639 should also assert busyView.view?.processExited == false; ExpiringUndoManager.removeAllActions() crashes from re-entrant deinit (latent upstream bug, no production caller: snapshot the set before clearing). Also: Move Split cross-window undo leaves the other window's half after a swap (concurrency review, narrowed by B-071)
Accept: each fixed or explicitly dismissed; suite green
Source: autopilot polish (B-071)
Done: 02fa5f775, 81126012d, 7c4403ba4, f971917cf. ExpiringUndoManager.removeAllActions no longer crashes on re-entry; B-071 undo-test polish; the cross-window Move Split undo limit is documented and parked as B-110 Decisions D-196..D-199.

## B-115 · In-app updates on (repo is public)   [done]
Issue: #119
Why: Leo finds and installs its own updates from GitHub Releases instead of manual DMG downloads (P4 everything through Leo)
Accept: Ghostty-Info.plist no longer forces SUEnableAutomaticChecks off, and the `auto-update` config (off/check/download, unset → Sparkle's first-launch "check automatically?" prompt) drives the updater again, with a test per value; a test parses a fixture copy of the published appcast and confirms the newest item, version and edSignature are read; in the isolated debug build, Check for Updates… reaches the public appcast and shows the available/up-to-date UI, not an error (shot, without clicking Install); build-app.sh's comment and docs/leo/ci.md's "Auto-update" section describe it as on, with the go-public checklist marked done
Out: moving hosting off GitHub Releases; delta updates; a separate beta channel; changes to the release workflow or signing; installing an update over any real Leo install (the end-to-end install check on Evan's laptop stays his step after the next release)
Source: Evan (/feature, 2026-09-30)
Inbox: 20260930T181536331640Z-c923592e#1
Done: 2026-09-30 · 1616be959, 33d913f26, 5136f6c76, d5b151c71, aba15d23a, bf2628285, a24ed1fae, 10bb68570 · D-220, D-221, D-222, D-223, D-224, D-225, D-226

## B-087 · Cursor looks unfocused after a row switch or palette Escape   [done]
Issue: #91
Why: B-071 verify saw a hollow (unfocused) cursor right after a row switch and after Escape closes the palette; pre-existing
Accept: after a row switch or dismissing the palette, the shown terminal is first responder and its cursor is focused; test
Source: autopilot polish (B-071)
Done: 2026-09-30 · 03136e14f, 09f7d4de2 · D-227

## B-088 · "Close Terminal?" confirm names the pane it closes   [done]
Issue: #92
Why: B-071 verify: the close confirm doesn't say which pane/row it will close, which is ambiguous beside a split
Accept: the confirm names the row/pane being closed; test
Source: autopilot polish (B-071)
Done: 2026-09-30 · c606e4f2d · D-228, D-229, D-230

## B-089 · Sidebar width persistence hardening   [done]
Issue: #93
Why: B-084 review: lastPersistedWidth records the requested width, not the applied one (narrow-then-widen launch could persist a clamped width); the pending branch's programmatic-width flag relies on pendingWidth always clearing via applyProgrammaticWidth; "leo.sidebarWidth" literal repeated 3x
Accept: lastPersistedWidth comes from the sidebar's actual frame after setPosition, with a harness case for narrow-then-widen; the flag is documented or dropped; one key constant; suite green
Source: autopilot polish (B-084)
Done: 2026-09-30 · 0cd940a68, 111c6aff9, d373aecc3, 5ea58f8a0, 1b956fa7c, 862fbb512, 5ee90bebb, e41196534 · D-231, D-232, D-233, D-234

## B-090 · Bug — a sidebar hidden at launch un-collapses, then re-collapses with animation   [done]
Issue: #94
Type: bug
Report: B-084 review/implementer: a sidebar that starts hidden is un-collapsed by the pending setPosition at first layout, then re-collapsed with an animation (pre-existing). Breaks P2 calm and "hidden with ⌘⇧L stays hidden"
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot polish (B-084)
Done: 2026-09-30 · 980ec80b4, 8e7cd5d02 · D-213, D-214

## B-091 · Wide sidebar truncates the content toolbar   [done]
Issue: #95
Why: B-084 verify: at a 420 pt sidebar in an 800 pt window, "Show Terminal Drawer" truncates
Accept: a content minimum width (or a sidebar maximum tied to window width) keeps content controls untruncated; test + screenshot
Source: autopilot polish (B-084)
Done: 2026-09-30 · 25f7b4bd7, 42ecc4794 · D-235, D-236, D-237, D-238

## B-092 · Bug — a fast quit-then-reopen can leave no Leo running   [done]
Issue: #96
Type: bug
Report: B-085 diagnosis: a new copy launched ~50 ms into the previous copy's quit (forced `open -n`) yields to the still-exiting copy under the single-instance lock, and then no Leo remains (1/5 forced, 0/24 via plain open). LaunchServices reports the dying copy isTerminated=false. Candidate fix: mark the lock "exiting" in applicationWillTerminate; a new copy that sees the mark blocks on flock instead of quitting (keeps D-051/D-053)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot polish (B-085)
Done: 2026-09-30 · 85ca7d75b, 712e5b926, 8094e6416 · D-215, D-216, D-217, D-218, D-219

## B-093 · Launch-window replacement polish   [done]
Issue: #97
Why: B-085 review/verify: with a hidden launch (`open -j`, login item hidden) the requested window may read isVisible=false so both windows stay; the queued close doesn't re-check the launch window is still visible (narrow double-close); after a request replaces the launch window the sidebar search isn't focused; plan file not amended for LeoLaunchPlaceholder, the palette change, the 300x150 floor
Accept: each fixed or explicitly dismissed with a test where behaviour changes
Source: autopilot polish (B-085)
Done: 2026-09-30 · 3d90cb41f, b09da3a64, 846d9b336, 6f0759f97, 5f7b9c4fb · D-239, D-240, D-241, D-242, D-243

## B-094 · B-085 integration test hardening   [done]
Issue: #98
Why: B-085 review: the launch-placeholder integration tests silently pass without a live Ghostty.App (use .enabled(if:)); the defer close is registered after a #require; drainMainQueue waits a fixed 4 turns; lastCascadePoint isn't restored; the newTab test lacks a launchWindow==nil assert
Accept: each fixed; suite green
Source: autopilot polish (B-085)
Done: 2026-10-01 · 17f1d88b6

## B-095 · Reopen and fallback New Window flash the palette   [done]
Issue: #99
Why: B-085 verify: Dock reopen and the fallback New Window still route through the palette (present-then-dismiss flash), unlike the launch window which now opens as the bare start screen (P2)
Accept: reopen and fallback New Window open the bare start screen with no palette flash; test
Source: autopilot polish (B-085)
Done: 2026-10-01 · 13d56313c · D-244, D-245

## B-096 · B-086 test and doc fixes   [done]
Issue: #100
Why: B-086 review: firstFillAfterAStartScreenLeaveKeepsTheFrame can never fail (initialSize is set after the refill and the size step is never called); LeoFirstAttachWindowSizeTests doc comment (~L141) wrongly says New Terminal can fill before the window shows
Accept: the test calls leoApplyInitialSize after setting initialSize and fails without the B-086 guard (or is dropped); the comment is corrected
Source: autopilot polish (B-086)
Done: 2026-10-01 · 0bc16b549

## B-097 · Bug — Reset Window Size shrinks a start-screen window   [done]
Issue: #101
Type: bug
Report: B-086 review (both lenses): Reset Window Size (returnToDefaultSize / reset_window_size) still reads the SwiftUI intrinsic size because container.initialContentSize stays nil for start-screen windows; the same class of shrink as B-086 when window-width/window-height are set. Suggested fix: set initialContentSize = leoConfiguredContentSize on first fill
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot polish (B-086)
Done: 2026-09-30 · d1161c857, 88c4d4088

## B-098 · B-072 environ test and Zig follow-ups   [done]
Issue: #102
Why: B-072 review: the Swift regression test fails without the fix only if environ was already on the heap at init (a host that inherits LANG can pass without the fix); the init OOM path has no test (std.testing.checkAllAllocationFailures on dupeEnvironBlock); the environ arena grows one copy per syncEnviron; io_impl.environ_initialized stays set after a sync
Accept: the regression test forces environ to move (or asserts its precondition); an allocation-failure test for dupeEnvironBlock; the other two fixed or documented; suite green
Source: autopilot polish (B-072)
Done: 2026-10-01 · 7a79610f8, 6b44c1a22, e0c6a8db1 · D-246, D-247, D-248, D-249, D-250

## B-099 · Flaky sidebar scroll test after a filter clears   [done]
Issue: #103
Why: LeoSidebarTerminalScrollTests/aRowSelectedWhileFilteredIsRevealedWhenTheFilterClears flaked once in B-071 verify and once in B-074's red run (the "no-such-agent" case), passing on rerun
Accept: root cause found and the test is deterministic (no timing-based waits); suite green on repeated runs
Source: autopilot polish (B-074)
Note: B-078 hint (unverified): in the "no-such-agent" case "No matches" replaces the list, so the table may be a fresh one revealed by onAppear; the test uses a Task.sleep+eventually pattern.
Done: 2026-10-01 · 2e7667d9b, 811717ef8, 6fcb8552c, 757c80895, 291915f91 · D-251, D-252, D-253, D-254, D-255

## B-100 · Hidden titlebar style: side-pane headers and corner inset   [done]
Issue: #104
Why: B-074 verify: in hidden style the editor/workspace-browser header rows now run to the window top and may sit flush (untested, not captured); the sidebar header is 14 pt from the rounded corner, a little tight
Accept: in hidden style the side-pane headers have the same top inset as the sidebar header; a layout test; screenshot
Source: autopilot polish (B-074)
Done: 50fdea4fa 32d413573 7c9cb2d1f. In hidden titlebar style the editor and workspace-browser headers centre on the sidebar header's line (10 pt D-169 inset, kept per D-169); layout test LeoSidePaneTitlebarStyleTests; suite 1941 green; shots B-100-1..4.

## B-101 · Launch-focus test gaps   [done]
Issue: #105
Why: B-075 review/verify: the key-view-loop rebuild timing is untested at real launch order (the test waits ~1 s for the search field before windowDidBecomeKey; if the rebuild runs before the field exists, Tab won't reach it until the window regains key — TerminalController+LeoLaunchFocus.swift:26-30); no unit test for "row shown → terminal surface becomes first responder" (verified only visually); the comment overstates when the loop refreshes after a sidebar/pane toggle
Accept: a test in real launch order proves Tab reaches the search field; a test that showing a row makes its surface first responder; comment corrected
Source: autopilot polish (B-075)
Done: c640ac20b f09c93245. Real-launch-order Tab test (parameterized .nextTurn/.immediately) proves Tab reaches the search field; row-shown → first-responder covered by B-087's LeoContentFocusTests.aRowSwitchFocusesTheShownTerminal; launch-focus comment corrected. No production change; suite 1941 green; mutation-checked.

## B-102 · Menu shortcut guard coverage   [done]
Issue: #106
Why: B-076 review: chooseAgentIsCommandO (LeoNoTabBarTests.swift:68) still filters inline and misses a bare O (use LeoMenuXib.claims(on:byAnyoneBut:)); the ⌘T guard exempts newTab: from the bare-T rule; the live-menu ⌘T check covers only Quick Terminal
Accept: ⌘O guard catches a bare O; New Terminal may hold only ⌘T; the live-menu check covers every item; each proved red by a mutation
Source: autopilot polish (B-076)
Done: 1f32b5966. ⌘O guard catches a bare O; New Terminal may hold only ⌘T (refines D-177); the live-menu check covers every item; each guard proved red by mutation. Tests only; suite 1948 green.

## B-103 · Calm-scroll test hardening   [done]
Issue: #107
Why: B-078 review polish: afterPendingUpdates only catches a scroll within ~5 dispatches (an animated/asyncAfter/Task.sleep scroll would pass); the tests park at offset 0 so a reset-to-top or a table rebuild goes unseen; the retitle case doesn't await its positive signal; the doc comment cites project history and omits D-129's "list reappears" half
Accept: the helper documents its window limit; tests park mid-list and assert table identity; retitle awaits the new row text before counting turns; comment fixed
Source: autopilot polish (B-078)
Done: 396984a56. Calm-scroll tests park mid-list, assert same-list identity, await the retitle's drawn signal before counting turns; helper documents its window; comments cite both halves of D-129. Tests only; each proved red by sabotage; suite 1948 green.

## B-104 · Shortcut hint polish   [done]
Issue: #108
Why: B-080 review: LeoMenuShortcutHint lacks @MainActor (LeoShortcutHints.swift:43); a function-key binding (super+f1) gives no hint where "⌘F1" could be spelled (:56); no test for publish-only-on-change (:95-96); theButtonsHintNamesTheMenuItemsLiveShortcut passes trivially if both sides are nil (LeoPlaceholderNewTerminalTests.swift:370); stale "(⌘T)" doc comment in LeoPlaceholderView.swift; the disconnected Choose Agent… tooltip hardcodes ⇧⌘R
Accept: each fixed or explicitly dismissed; tests for the function-key and unchanged-sync cases
Source: autopilot polish (B-080)
Done: 3612df84d 83224b8a9. LeoMenuShortcutHint is @MainActor; hints spell F-keys (⌘F1); publish-only-on-change and function-key tests; the nil==nil trivial pass fixed; stale (⌘T) comment fixed; the disconnected Choose Agent… tooltip reads Reconnect's live shortcut. F-key config rebinds reaching menus dismissed as out of scope (follow-up filed). Suite 1952 green; shots B-104-1..2.

## B-105 · Terminals-close landing polish   [done]
Issue: #109
Why: B-081 review: the top landing after the last shell closes also fires when the Terminals section was already scrolled off, moving rows the user was reading (P2); removing the !isFiltering guard (LeoTerminalsSectionExit.swift:83) fails no test; the top landing sits 10 pt below the true top (scrollTo on the first section can't reach offset 0 past the table's top margin)
Accept: the landing happens only when the Terminals section was on screen; a test pins the filter guard; the top landing reaches the list's launch offset, or a comment explains why it doesn't
Source: autopilot polish (B-081)
Done: 5ce958ac9 75c512e4c 1b9d09aed. Closing the last shell lands only when the Terminals section was on screen (refines D-187); the top landing reaches the launch offset (refines D-185); a test pins the filter guard. Promoted light→full (163-line diff); 1 fix round (cell-reuse flake fixed deterministically). Suite 1962 green ×3; shots B-105-1..4.

## B-106 · Selected agent row unhighlighted after the last shell closes   [done]
Issue: #110
Why: B-081 implementer: after the last Terminals row closes, the selected agent row isn't highlighted while it's off screen
Accept: the selected agent row shows its selection highlight once revealed, with a test
Source: autopilot polish (B-081)
Done: 6b08d7233 c1b36b866. Didn't reproduce: the selected agent row is already highlighted once revealed after the last shell closes (fails when the selection's agent fallback is removed). Regression test added (isSelected, selectedRowIndexes, pixel probe); no production change.

## B-107 · Row hand-on polish after a split pane closes   [done]
Issue: #111
Why: B-082 review: the row goes to the first pane in tree order, not the pane upstream focuses next (focusedSurface is stale at both call sites), so the sidebar selection can differ from keyboard focus; adoption runs a turn late (run pending reconciles synchronously at the top of confirmReplacingContent/showInContent/reveal); the `controller.window != nil` comment overstates "window open"; the fate() doc doesn't mention an adopted row in a [row, plain] tree; the verifier saw the survivor's "Last login" lines scroll away on reflow (unconfirmed)
Accept: the row follows upstream's next-focus pane (or the doc says tree order), with a test; a same-turn adoption test; the comments are corrected
Source: autopilot polish (B-082)
Done: 0ede659d9 0c129e5cd 5679f7b0a. A closed row hands on to upstream's next-focus pane (refines D-191), in the same turn (pending reconciles drain at the top of showInContent/reveal/confirmReplacingContent); tests for next-focus and same-turn switch; comments corrected; Last-login reflow assessed (upstream/shell). Suite 1969 green; shots B-107-1..5.

## B-108 · Undo-restored split panes get no terminal handle   [done]
Issue: #112
Why: B-082 review: close the row's pane, undo the close, then undo New Split (or close the carried-on row's pane): the restored pane has no handle and is orphaned again. Not a regression; overlaps B-058
Accept: a failing test reproduces it; restored panes are adopted or reachable from a row
Source: autopilot polish (B-082)
Done: 4540801bc dda028e02 f8878eeca 8f0d20276 05160bf62. Undo-restored plain-shell panes get their Leo handle back (re-registered, never adopted handle-less), so they are reachable as plain splits beside the carried-on row; same mechanism for any undo/redo; failing test first; same-turn close test. 1 fix round. Suite 1975 green; shots B-108-1..10.

## B-109 · Closed split pane's shell lingers ~40 s   [done]
Issue: #113
Type: bug
Why: B-082 verify: after File > Close on a split pane, its shell (pid 36119) was still alive 2 s later and gone about 40 s later
Accept: confirm or rule out with a test; if real, closing a pane ends its shell promptly
Source: autopilot polish (B-082)
Question: couldn't reproduce — a test shows a closed pane's shell lives only for the Close Terminal undo window (undo closure holds the tree; undo-timeout 5 s default): view freed 5.1–5.25 s after close, zsh reaped right after; forgetting undo ends it in 0.13–1.13 s; ⌘Z within the window restores the same shell. B-082's "gone ~40 s later" was likely just the next check. Pin tests + a doc comment are on autopilot-shelved/B-109 (unreviewed). Work kept on autopilot-shelved/B-109. Reply "B-109: close" to close it, or "B-109: <more detail>" to retry.
Answer: close
Done: closed — not reproducible (Evan)

## B-110 · Dragging a Leo surface between windows: rows, window ownership and undo   [done]
Issue: #114
Why: B-083 (point 5, parked): the host keeps surface S under window A after splitDidDrop or drag-to-new-window; the Move Split undo halves misbehave after either window swaps, and ⌘Z can free S's shell without a confirm once the redo expires (P2: nothing dies without asking). Candidate fixes: (a) a swap-generation guard in upstream's cross-window branches, or (b) moving row ownership on drop
Accept: failing tests reproduce the orphaned ownership and the unconfirmed shell free; after the fix a moved surface belongs to (and is reachable from) the window it's in, and no undo path frees a shell without asking
Source: autopilot (B-083 dismissal)
Question: runner timed out after 3h — last known step: build mode, fix round 2 of 3 in progress (review rounds 1–2 found races: pre-reconcile ordering and the focus a drop's undo resigns; both reproduced and mostly fixed); lane's last commit 1eee9b5b0 "test(B-110): the focus a drop's undo resigns, as a pure decision". Work kept on autopilot-shelved/B-110 (15 commits: handles follow surfaces across windows, the coordinator re-keys moved agents, a guarded Move Split undo). I'd pick: retry next run from that branch with the hard implementer.
Answer: accept your recommendation (retry next run from that branch with the hard implementer)
Done: 61ec5587a 8c20a8ec1 97298b975 a6677ec8f 0345263dc 156175f86 b8bf446b9 62d4b116d 6188d2a81 9e11ff026 fd137a606 64dcb93a1 32844dda5 4a4912ceb 1eee9b5b0 010c44805 e3ed26ed3 2fa263ea6 (merged in 19fef2940; 4659 tests, concurrency review). A moved surface belongs to the window it is in; a cross-window move is one guarded Move Split undo that does nothing after a swap in either window, so no shell is freed unasked. Decisions D-784, D-796..D-803.
Verified: not visually verified — cross-window drag not safely drivable in the debug app; tests only

## B-177 · Context menu on Terminals rows   [done]
Issue: #180
Why: plain-shell rows get the same right-click affordances agent rows have, so managing shells doesn't need the File menu (P1 every action has a menu item; P6 the sidebar is the navigation)
Accept: right-clicking a Terminals row shows a menu with Rename…, Close (same confirm as File ▸ Close when a process is running), and the row's split/pane actions that already exist in menus (e.g. Split Right, Reveal in content); Rename sets a custom row title that sticks over the shell's own title changes until cleared (an empty name restores the live title); custom titles persist across an app restart wherever the shell row is restored (window restoration); tests for each action and the persistence, plus a debug-build screenshot of the menu and a renamed row
Out: renaming agent rows (daemon-owned names); drag-to-reorder; new keyboard shortcuts
Source: Evan (/feature, 2026-10-03)
Inbox: 20261002T013226996464Z-7ea15972#1
Done: fd55a3a90 d8d41b5da 10651dd62 (1996 tests). Terminals rows get a context menu: Show, Split Right, Split Down, Rename…, Close (asks like ⌘W when busy). Rename sets a custom title on the surface that sticks over OSC titles; blank restores the live title. Title persists via surface encode/decode (round-trip test only: no shell row is restored at launch today). Decisions D-284–D-292. Verified: shots B-177-0..7 (menu, Rename sheet, renamed row sticking after cd, cleared to live title, close). 1 fix round (pinned that no hidden row keeps a busy split for Close).

## B-176 · New Agent in Worktree from a sidebar row   [done]
Issue: #181
Why: branch a parallel agent off an existing agent's repo without leaving the app (P4 everything through Leo; P1 every action has a menu item)
Accept: an agent row's context menu has "New Agent in Worktree…", opening the New Agent sheet prefilled with that agent's template, host and owner/repo plus a required branch field; submitting runs the spawn with --worktree <branch> on the agent's host (local and remote, tested with a fake runner) and selects the new agent's row; the item is disabled for agents with no owner/repo; screenshot of the menu and the prefilled sheet
Out: carrying the source agent's context or prompt over; basing on the source agent's branch (base stays origin HEAD); worktree cleanup/removal; a shortcut beyond the menu item
Source: Evan (/feature, 2026-10-03)
Inbox: 20261001T230248695398Z-abe4ea92#1
Done: 7f3a25018 233fae09f 6d8f5f392 cc9a85fa0 (2015 tests). Agent rows get "New Agent in Worktree…" (after Open in New Window; disabled with no owner/repo), opening the New Agent sheet in a worktree mode: template prefilled, host and repo read-only, required branch. Create spawns through the host's daemon API with branch = worktree, and selects the new row; a host switch mid-sheet blocks Create. Decisions D-293–D-301. Verified: shots B-176-1..3 (menu, prefilled sheet; never submitted). Remote covered by fake-daemon tests only. 1 fix round (host/daemon race; a selectedHost guard that failed open).

## B-111 · Undo docs and test-name polish   [done]
Issue: #115
Why: B-083 review: leoForgetContentUndo's doc (TerminalController+Leo.swift:68-71) says "Close Terminal + replace", which fits only splitDidDrop (say "one action per window") and understates the cross-window effect (name the B-110 shell-free risk); redundant removeAllActions(withTarget:) before leoRemoveActionsTestsCanReplay at LeoTerminalControllerEditorCloseTests.swift:~99; rename removeAllActionsDropsExpiringUndosWithoutReentering to ...WithoutAnExclusivityViolation; the removeAllActions() comment doesn't mention the explicit expire() plus the idempotent second expire
Accept: each fixed or explicitly dismissed; suite green
Source: autopilot polish (B-083)
Done: b76844890 0203d466f (2015 tests). Docs: leoForgetContentUndo names the per-window Move Split halves and B-110's shell-free risk; removeAllActions() documents its explicit expire(). Renamed the exclusivity test; dropped two removeAllActions(withTarget:) calls the replay helper covers. Not visually verified: no UI change. Decision D-302.

## B-112 · Finish test isolation for LeoRuntime / LeoAgentActions   [done]
Issue: #116
Why: B-061 review: LeoRecordingTemplateRunner nearly duplicates the private TemplateSSHRunner (LeoAgentActionsTests.swift:293) — merge them with an injectable stdout; LeoRuntime tests still run the real local `leo template list` via LeoCLI(); LeoAgentActions.init still defaults processRunner to the real runner (about 10 tests rely on it)
Accept: one shared template-runner fake; LeoRuntime tests inject a fake LeoCLI runner; LeoAgentActions.init has no real-runner default and no test spawns a real process for templates
Source: autopilot polish (B-061)
Done: 6c370c99c 925854efc 05b50deec (2017 tests). One shared template-runner fake (LeoRecordingTemplateRunner(templates:)) and LeoCLI.recordingForTests; every template path in tests uses it; LeoAgentActions and LeoCLI have no real-runner default, so a test that forgets a fake fails to compile. Gated concurrency fakes kept separate. Verified: shots B-112-1..5 (New Agent template list still loads). Decisions D-303–D-305.

## B-113 · Sidebar button bar polish   [done]
Issue: #117
Why: B-065 review: LeoSidebarButton.send duplicates LeoPlaceholderNewTerminal.send and `newTab:` is defined twice (route the placeholder closures through LeoSidebarButton, TerminalView.swift:173-176, 200-203, 322-323); the start-screen placeholder closures still capture self in TerminalView (the capture that leaked displaced surfaces from the sidebar) — check for a leak; swapping the two closures in LeoSidebarView.perform passes every test (add a view-glue test with recording closures); parameterize the footer layout test over failed/loading states; the Quick Terminal glyph (rectangle.tophalf.inset.filled, also Split Up's) doesn't read as a drop-down terminal; the start screen says "Show Terminal Drawer" while the menu and button say "Quick Terminal"
Accept: each fixed or explicitly dismissed; one naming for the quick terminal; tests for the closure wiring and footer states
Source: autopilot polish (B-065)
Done: ed647aea6 4dcfc5918 1e7158bb5 8cb00814a (2023 tests). "Quick Terminal" everywhere (start screen no longer says Show Terminal Drawer); Quick Terminal glyph menubar.arrow.down.rectangle; the start screen uses the sidebar footer's buttons via one LeoSidebarButtonActions value (LeoPlaceholderNewTerminal deleted, newTab:/send defined once); no leak found, self capture removed anyway with weak-reference tests; footer layout test parameterized over failed/loading. Verified: shots B-113-1..7. Decisions D-306–D-310.

## B-114 · runtests.sh misses parameterized test failures in its grep   [done]
Issue: #118
Why: B-065 implementer: runtests.sh's failure grep misses parameterized tests (names with `(_:)`); only the summary count catches them
Accept: the failure list names parameterized failures; verify.md updated
Source: autopilot polish (B-065)
Done: e113fee0e a5e1b3de8 (2023 tests). The test runner is now tracked at macos/scripts/leo-runtests.sh (scratchpad/runtests.sh retired) and its failure list names parameterized failures (`foo(_:) with N test cases failed`); parse test macos/scripts/test_leo-runtests.sh (5/5). verify.md updated. Not visually verified: no UI change. Decisions D-311–D-313.

## B-116 · Sidebar programmatic-width doc comment   [done]
Issue: #120
Why: B-090 review polish
Accept: applyProgrammaticWidth's doc comment (LeoSplitViewRepresentable.swift) says a collapsed sidebar drops the pending width and gets it when shown
Source: autopilot polish (B-090)
Done: 8a83a617d (2023 tests). applyProgrammaticWidth doc comment now says a collapsed sidebar drops the pending width and gets it when shown; reviewer and verifier checked each claim against the code. Not visually verified: no UI change.

## B-117 · verify.md: sidebar toggle menu path reads Hide/Show   [done]
Issue: #121
Why: B-090 verify couldn't find "Agents ▸ Show Agents Sidebar" while the sidebar was visible (the item reads "Hide Agents Sidebar" then)
Accept: verify.md's GUI tips name the toggle as Show/Hide Agents Sidebar depending on state
Source: autopilot polish (B-090)
Done: no code change — verify.md (orchestrator) now names the toggle Show/Hide Agents Sidebar by state, in the peekaboo example and the Agents menu tip.

## B-118 · Single-instance: reject a marked pid that isn't this bundle   [done]
Issue: #122
Why: compare proc_pidpath or bundle ID as well as the uid before waiting on a marked pid; shrinks the same-user pid-reuse wait risk (security + concurrency)
Accept: compare proc_pidpath or bundle ID as well as the uid before waiting on a marked pid; test where behaviour changes
Source: autopilot polish (B-092)
Done: 882b0040f (2029 tests). Before waiting on a marked pid, single-instance now checks it is a copy of this bundle (bundle ID + CFBundleExecutable from its Info.plist, read safely); unreadable identity takes the bounded ~5 s path. Verified: shots B-118-1..2 (still yields to a real copy; survives a quit race). The wait branch itself is covered by unit tests only. Decisions D-314–D-319.

## B-119 · Single-instance: log when the release retry runs out   [done]
Issue: #123
Why: log an error naming the pid and pause count when the release retry is exhausted, so a stuck-mark yield is distinguishable in the field
Accept: log an error naming the pid and pause count when the release retry is exhausted, so a stuck-mark yield is distinguishable in the field; test where behaviour changes
Source: autopilot polish (B-092)
Done: 819fa9299 (2030 tests). When the instance-lock release retry runs out, single-instance now logs an error naming the pid and pause count (existing leo logger, injected logError sink with a test). Not visually verified: log-only change. Decisions D-320–D-321.

## B-120 · Single-instance: fix maxReleasePauses doc comment   [done]
Issue: #124
Why: the attempt doc comment says "maxReleasePauses times (seconds; …)" but the constant is a count, ~5 s total
Accept: the attempt doc comment says "maxReleasePauses times (seconds; test where behaviour changes
Source: autopilot polish (B-092)
Done: fdbdb1a36 (2030 tests). The attempt doc comment now describes maxReleasePauses as a pause count (2,500 × 2,000 µs ≈ 5 s); also reworded the B-119 pid-line comment. Not visually verified: comments only.

## B-121 · LeoTestProcess.gone() pid reuse flake   [done]
Issue: #125
Why: gone() returns a reaped pid that can be reused; re-check ESRCH just before use
Accept: gone() returns a reaped pid that can be reused; test where behaviour changes
Source: autopilot polish (B-092)
Done: 4dba68680 (2034 tests). LeoTestProcess.gone() checks the pid is still free at hand-out (injectable probe, 5 bounded retries, EINTR-safe waitpid) so a test never gets a pid a live process reused. Not visually verified: test support only. Decisions D-322–D-324.

## B-122 · Test Return To Default Size menu enabled state   [done]
Issue: #126
Why: a test for the Return To Default Size menu item's enabled state (validateMenuItem/isChanged) on a filled start screen
Accept: a test for the Return To Default Size menu item's enabled state (validateMenuItem/isChanged) on a filled start screen
Source: autopilot polish (B-097)
Done: e18cc1bac (2036 tests). Two tests pin the Reset Window Size (Return To Default Size) menu item enabled state on a filled start screen; shown able to fail by reverting the B-097 fix and by inverting validateMenuItem. Not visually verified: tests only. Decision D-325.

## B-123 · Updater mayPerform adapter test   [done]
Issue: #127
Why: test updater(_:mayPerform:) beyond the pure UpdatePolicy.mayCheck (both B-115 reviewers)
Accept: test updater(_:mayPerform:) beyond the pure UpdatePolicy.mayCheck (both B-115 reviewers)
Source: autopilot polish (B-115)
Done: 0d97ffa3c (2039 tests). UpdateDelegateTests exercise the real updater(_:mayPerform:) adapter (allowed and refused paths, and the error it returns) through an unstarted SPUUpdater subclass; no product seam added; shown able to fail by mutation. Not visually verified: tests only. Decision D-326.

## B-124 · Name UpdateDelegate error constants   [done]
Issue: #128
Why: inline error code 1 and domain string in UpdateDelegate.swift:119 should be named constants
Accept: inline error code 1 and domain string in UpdateDelegate.swift:119 should be named constants
Source: autopilot polish (B-115)
Done: 9893742e4 (2039 tests). The update check-refusal error code and domain are named constants UpdateDriver.CheckRefusal.{domain,code}; UpdateDelegateTests use them. Not visually verified: refactor, no UI change. Decisions D-327–D-328.

## B-125 · GhosttyMouseStateTests launch arguments   [done]
Issue: #129
Why: it uses activate(), not launch(); confirm -SUEnableAutomaticChecks NO applies or switch to launch()
Accept: it uses activate(), not launch(); confirm -SUEnableAutomaticChecks NO applies or switch to launch()
Source: autopilot polish (B-115)
Done: bb76eeb16 (2039 tests). GhosttyMouseStateTests and GhosttyCommandPaletteTests now launch() the app first, so -SUEnableAutomaticChecks NO (D-224) applies; activate() attached to an already running app without its arguments. UI tests aren't run by leo-runtests.sh: compile-verified only. Not visually verified: UI-test code only. Decisions D-329–D-330.

## B-126 · Pin update defaults reset before startUpdater   [done]
Issue: #130
Why: the migration-before-startUpdater order (AppDelegate.swift:313) has no test or comment pinning it
Accept: the migration-before-startUpdater order (AppDelegate.swift:313) has no test or comment pinning it
Source: autopilot polish (B-115)
Done: 7e46debf8 (2040 tests). Launch now runs reset defaults → apply config → start updater through UpdateLaunchSequence.run, and UpdateLaunchSequenceTests pins the order (shown failing with it reversed). Not visually verified: launch-code reorganisation only. Decisions D-331–D-333.

## B-127 · Appcast fixture refresh note   [done]
Issue: #131
Why: AppcastFixtureTests hard-codes 18527/0.5.0 against a #filePath fixture; document refreshing both together
Accept: AppcastFixtureTests hard-codes 18527/0.5.0 against a #filePath fixture; document refreshing both together
Source: autopilot polish (B-115)
Done: abe0f1962 (2040 tests). AppcastFixtureTests names its expected values (newestVersion/newestShortVersion) and documents refreshing the fixture and both constants together, verbatim, in one commit. Not visually verified: test docs only. Decisions D-334–D-335.

## B-128 · Update permission prompt shows twice at launch   [done]
Issue: #132
Why: B-115 verify: the pill and Sparkle's standard alert both asked "Check for updates automatically?" at launch (likely no terminal window visible yet); ci.md says pill popover only
Accept: B-115 verify: the pill and Sparkle's standard alert both asked "Check for updates automatically?" at launch (likely no terminal window visible yet); ci.md says pill popover only
Source: autopilot polish (B-115)
Done: a135885de d5c5f68ee d0c990083 3ac5e5321 d4f4f67a3 (2044 tests). The automatic-updates question is asked once, in the pill popover, never in Sparkle's alert; with no window yet it waits for the first window, survives closing the last window, and Check for Updates… while it is pending opens a window for the pill. ci.md updated. Verified: shots B-128-1..6. 1 fix round (a manual check while asking overwrote the request; test window cleanup). Decisions D-336–D-340.

## B-129 · Debug update alert offers auto-install checkbox   [done]
Issue: #133
Why: B-115 verify: Sparkle's standard permission alert offers "Automatically download and install updates" in Debug builds; hide it or make it inert there
Accept: B-115 verify: Sparkle's standard permission alert offers "Automatically download and install updates" in Debug builds; hide it or make it inert there
Source: autopilot polish (B-115)
Done: d1cbb8942 (2045 tests). Debug builds set Sparkle's SUAllowsAutomaticUpdates=NO (Info.plist, Debug only), so no Sparkle alert offers Automatically download and install updates; a test pins the Debug plist. Verified: shots B-129-1..4 (update-found alert with no checkbox; nothing clicked). Decisions D-341–D-342.

## B-130 · App menu says About Ghostty   [done]
Issue: #134
Why: B-115 verify: the app menu still lists "About Ghostty" (pre-existing); should read About Leo
Accept: B-115 verify: the app menu still lists "About Ghostty" (pre-existing); should read About Leo
Source: autopilot polish (B-115)
Done: 342cba7a4 (2048 tests). The app menu reads About Leo (also in Debug) and the About window names Leo; LeoAboutMenuTests pins the menu title. Verified: shots B-130-1 (app menu, screen) and -2 (About window). Remaining Ghostty strings filed as a branding sweep. Decision D-343.

## B-219 · Agents stuck in errored state in the sidebar while working fine   [done]
Issue: #223
Type: bug
Report: agents are stuck in errored state in the sidebar even though theyre working fine
Update (2026-11-14): accept your recommendation (send the leo agent the bug report plus a failing Go test spec (TestAgentHookAfterClearStillTransitionsAttention), add three Swift pin tests here, and add no app-side "hide errored while running" rule (would break D-011 and principle 2); you then release+restart the daemon)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: Evan (/issue, 2026-10-04)
Inbox: 20261004T000358126791Z-1ba543a9#1
Question: Root cause is in the leo daemon, not the app: `isAgentHookSession` (leo internal/web/handlers_attention.go:80-105) drops every attention hook whose session_id differs from the stored record's, and /clear never updates the stored id (agentstore/store.go:119). After the 2026-10-03 11:39 tmux-server restart set everything to errored, the /cleared agents (leo, leoterm, blackpaw-games-site) have stayed running+errored for ~35 h; agents not /cleared recover normally. The app's reducer already supersedes errored on a newer revision. I'd pick: send the leo agent the bug report plus a failing Go test spec (TestAgentHookAfterClearStillTransitionsAttention), add three Swift pin tests here, and add no app-side "hide errored while running" rule (would break D-011 and principle 2); you then release+restart the daemon. Reply "B-219: yes" to go. Work kept on autopilot-shelved/B-219 (no commits).
Answer: accept your recommendation (send the leo agent the bug report plus a failing Go test spec (TestAgentHookAfterClearStillTransitionsAttention), add three Swift pin tests here, and add no app-side "hide errored while running" rule (would break D-011 and principle 2); you then release+restart the daemon)
Done: 3ed071fec f928cc679 (merged in ba49266d9). Three LeoKit pins: newer revision supersedes errored, never hidden, same/older-revision working doesn't clear it. Residual daemon gap (missed SessionStart) + Go test spec sent to the leo agent. Decisions D-785, D-789..D-792.
Verified: not visually verified — tests-only LeoKit change, no UI

## B-220 · ssh fails in in-app terminals: missing ghostty binary in Leo.app   [done]
Issue: #224
Type: bug
Report: i cant use ssh in the in-app terminals ~ arm64 ❯ ssh evan@10.0.4.16                                                                                                                                          miniforge3-arm64 ssh:4: no such file or directory: /Applications/Leo.app/Contents/MacOS/ghostty
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: Evan (/issue, 2026-10-04)
Inbox: 20261004T004211350709Z-7fddc581#1
Done: 29ebbb822 (2051 tests, lint clean). A build phase links Contents/MacOS/ghostty -> Leo (relative), so the shell-integration ssh wrapper finds the binary; 3 new tests failed before the fix. Verified: wrapper's exact `ghostty +ssh … -- -G localhost` line ran rc=0 in the debug app; shots B-220-1..3. Decisions D-344–D-345. Note: 3 focus/key-window tests fail on this host on every run, also without this change (environmental).

## B-221 · CI never runs .github/scripts/leo/tests/test_*.sh   [done]
Issue: #225
Type: bug
Report: CI never runs .github/scripts/leo/tests/test_*.sh (incl. test_info-plist-valid.sh, test_sparkle-key-check.sh) — no leo-*.yml step loops over them, so a regression like the B-129 #ifdef in Ghostty-Info.plist only surfaces when a release fails. Add a step (leo-ci or leo-build) that runs every test_*.sh and fails the job on any failure.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: Evan (/issue, 2026-10-04)
Inbox: 20261004T205201781706Z-77d0eac5#1
Done: 3eac947b4 8e9147557 34fe5d427 (2051 tests, lint clean, actionlint clean). New `.github/scripts/leo/run-tests.sh` runs every test_*.sh (9/9 pass) and leo-ci.yml calls it; a guard test (red at base, green after) fails if no CI step runs it. Not visually verified: no UI change. Decisions D-346–D-348.

## B-222 · sparkle-key-check.sh hides PlistBuddy parse errors   [done]
Issue: #226
Type: bug
Report: .github/scripts/leo/sparkle-key-check.sh drops PlistBuddy stderr (2>/dev/null), so an unreadable/invalid Info.plist is reported as a SUPublicEDKey mismatch/missing instead of a parse error (this misled the leo-v0.7.0 release diagnosis). Capture stderr and surface it in the ::error:: line; add a test with an invalid plist.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: Evan (/issue, 2026-10-04)
Inbox: 20261004T205201781706Z-77d0eac5#2
Done: b8581509f 47482639c (2051 tests, lint clean; run-tests.sh 10/10). Root cause was worse than reported: PlistBuddy prints "Error Reading File: …" to stdout, which the script used as the expected key. It now reports parse/unreadable/missing-key errors with PlistBuddy's output in the ::error:: line; new test failed 2/4 at base, 4/4 after under /bin/bash 3.2. Not visually verified: no UI change. Decisions D-349–D-351.

## B-131 · B-087 focus test hardening   [done]
Issue: #135
Why: LeoContentFocusTests: drive Escape via LeoPickerPresentation.commit(.cancel) not panel.dismiss() (45-48); #require(window.isKeyWindow) after dismiss in the split test (154); row-switch guard doc says it covers the host step only (24-36)
Accept: LeoContentFocusTests: drive Escape via LeoPickerPresentation.commit(.cancel) not panel.dismiss() (45-48); #require(window.isKeyWindow) after dismiss in the split test (154); row-switch guard doc says it covers the host step only (24-36)
Source: autopilot polish (B-087)
Done: 516c57d9e (2051 tests, lint clean). Escape now goes through the panel key path to LeoPickerPresentation.commit(.cancel); both palette tests #require the window to be key again (old file passed vacuously under a mutation that skipped orderOut); row-switch guard doc narrowed to the host step. Not visually verified: test-only. Decisions D-352–D-353.

## B-233 · Workspace browser reports lost host connection   [done]
Issue: #236
Type: bug
Report: browsing files doesnt even work says it lost connection to the host
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: Evan (/issue, 2026-10-05)
Inbox: 20261005T223845014618Z-e87d3338#1
Done: 8a23dede5 b3a182a55 f3913f58c 13d7da667. Workspace browsing retains the host subsystem path and falls back safely when rejected. Independent full review and 2,067 tests/222 suites + strict SwiftLint passed. Remote GUI not visually verified (no safe remote fixture). Decision D-354.


## B-234 · Surfaced files report lost host connection   [done]
Issue: #237
Type: bug
Report: same issue with surfacing files, same error (says it lost connection to the host) — likely same root cause as the file-browsing bug logged just before this
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: Evan (/issue, 2026-10-05)
Inbox: 20261005T224249855758Z-b473c7f0#1
Done: 8a23dede5 b3a182a55 f3913f58c 13d7da667. Covered by B-233: shared regression lists an absolute workspace and reads an absolute surfaced-file path through the same SFTP accessor. Independent full review and 2,067 tests/222 suites + strict SwiftLint passed. Remote GUI not visually verified (no safe remote fixture). Decision D-354.


## B-232 · Drop files into an agent's workspace (local + SSH)   [done]
Issue: #238
Why: Drag files from Finder onto an agent and they land in its workspace through the same file backend locally and over SFTP — principles 3 (Local = remote) and 4 (Everything through Leo). Two drop targets: the workspace browser (into the dropped-on folder, or root) and the agent terminal (upload into the workspace, then type the workspace path at the prompt instead of the local Mac path a remote agent can't read).
Accept: Dropping one or more Finder files on a workspace-browser folder writes them there via both local and SFTP backends (tested) and the browser lists them; dropping files on an agent terminal uploads them into the workspace and inserts the shell-escaped workspace paths, not local paths (tested for a remote daemon); a name clash or failed upload is shown plainly and never silently overwrites (tested); a screenshot of each drop target taking a drop from the isolated debug build
Out: folder/recursive drops; drag-out from Leo to Finder; progress UI beyond a simple in-flight indicator; clipboard-paste upload; drops on plain-shell rows with no agent workspace
Source: Evan (/feature, 2026-10-05)
Inbox: 20261005T223808026251Z-abc8b354#1
Question: Final fix limit reached. Remaining blockers: reject NUL anywhere in source URLs; bound or stream source buffering; add transport-level lost-RENAME coverage; resolve independent focus/palette suite failures. Work kept on autopilot-shelved/B-232. Generated artifacts were preserved separately. I'd pick finishing these scoped fixes in a later run; D-355 already settles SFTP semantics.
Answer: finish from autopilot-shelved/B-232 (reject NUL in source URLs, bound/stream source buffering, transport-level lost-RENAME coverage; triage the focus/palette suite failures separately if they're unrelated)
Done: e1b8cf49f d4dae18b5 2727c952a 965ef9196 ed680acb4 38bc36047 77e21483f

## B-132 · Focused-surface report ordering on split open   [dropped]
Issue: #136
Why: focusedSurface didSet posts .leoFocusedSurfaceDidChange before register(), so a brief nil focus report is possible (GhosttyAttachContentHost.swift:470, same in fillPlaceholder); move the assignment after register
Accept: focusedSurface didSet posts .leoFocusedSurfaceDidChange before register(), so a brief nil focus report is possible (GhosttyAttachContentHost.swift:470, same in fillPlaceholder); move the assignment after register
Source: autopilot polish (B-087)
Question: Shared focus/palette verification failures predate B-132: same three failures on older default-main 3dadd1e42, fixtureless lane, and full lane; new ordering tests pass, both reviews clean. Work kept on autopilot-shelved/B-132 (815c1719d). I’d pick diagnosing shared AppKit focus scheduling first, using B-136/B-230 as related leads, then re-verifying this lane.
Answer:
Dropped: 2026-11-17 — shelved polish; ordering fix never landed and nothing user-visible depends on it


## B-133 · Close-confirm polish   [done]
Issue: #137
Why: guard surfaceTree.contains(node) before leoConfirmClosingPane (TerminalController.swift:950-955); narrow title cleaning in LeoCloseConfirmation.swift:43-49 so ZWJ emoji survive and spacing matches the sidebar; add a left/right hint when two panes share a name
Accept: guard surfaceTree.contains(node) before leoConfirmClosingPane (TerminalController.swift:950-955); narrow title cleaning in LeoCloseConfirmation.swift:43-49 so ZWJ emoji survive and spacing matches the sidebar; add a left/right hint when two panes share a name
Source: autopilot polish (B-088)
Done: 8e6eda39d, 97ce0fef34

## B-134 · Clamped sidebar regrows to its stored width on widen   [done]
Issue: #138
Why: B-089 verify: after a window narrows and widens again, the sidebar stays ~195 pt until relaunch; regrow it toward the stored width
Accept: B-089 verify: after a window narrows and widens again, the sidebar stays ~195 pt until relaunch; regrow it toward the stored width
Source: autopilot polish (B-089)
Done: no code change — existing D-237 implementation and resize tests; fresh independent 2,072-test suite passes.

## B-135 · Sidebar width comment refresh   [done]
Issue: #139
Why: LeoSplitViewRepresentable :240 and clearProgrammaticWidthFlagSoon still say the resize notification "arrives on a later layout pass"; class doc :195-198 should say "when the user moves the sidebar's divider"
Accept: LeoSplitViewRepresentable :240 and clearProgrammaticWidthFlagSoon still say the resize notification "arrives on a later layout pass"; class doc :195-198 should say "when the user moves the sidebar's divider"
Source: autopilot polish (B-089)
Done: 59f98e25d

## B-136 · Serialize event-posting test suites   [done]
Issue: #140
Why: mouseDragDivider and LeoSidebarCommandClickTests.click share the app event queue in a parallelizable plan; serialize them
Accept: mouseDragDivider and LeoSidebarCommandClickTests.click share the app event queue in a parallelizable plan; serialize them
Source: autopilot polish (B-089)
Done: de79492d7d8eb453aca41fdb26f739cc21339db6
Note: 2026-10-06 run stopped on three pre-existing focus/palette failures; B-132 baseline comparisons exclude its changes. Shared AppKit scheduling is the suspected mechanism, not yet an isolated cause. Inspect alongside B-230 before broadening this item.


## B-137 · runtests.sh baseline note for ConfigTests   [done]
Issue: #141
Why: runtests.sh labels ConfigTests/errorsEmptyForValidConfig an "expected baseline failure", contradicting verify.md; drop the label
Accept: runtests.sh labels ConfigTests/errorsEmptyForValidConfig an "expected baseline failure", contradicting verify.md; drop the label
Source: autopilot polish (B-089)
Done: no code change — already satisfied by B-114 (a5e1b3de8): the tracked macos/scripts/leo-runtests.sh no longer labels ConfigTests/errorsEmptyForValidConfig a baseline failure (grep "baseline" → 0).

## B-138 · Start-screen button row adapts below 450 pt content   [done]
Issue: #142
Why: content can still fall under 450 pt (window < ~651 pt, hidden sidebar in a < 450 pt window, a narrow split leaf, a side pane open) and the start-screen buttons truncate; let the row adapt (e.g. ViewThatFits)
Accept: content can still fall under 450 pt (window < ~651 pt, hidden sidebar in a < 450 pt window, a narrow split leaf, a side pane open) and the start-screen buttons truncate; let the row adapt (e.g. ViewThatFits)
Source: autopilot polish (B-091)
Done: a7f3215aebe6041ae270f2dcc32f39e3f45521b9

## B-139 · B-091 resize test hardening   [done]
Issue: #143
Why: add a per-step "clamp never shows" frame check in the live narrowing test; use a 1 pt tolerance in LeoFirstAttachWindowSizeTests.swift:193
Accept: add a per-step "clamp never shows" frame check in the live narrowing test; use a 1 pt tolerance in LeoFirstAttachWindowSizeTests.swift:193
Source: autopilot polish (B-091)
Done: 91b448d74520b0b7f7bc4a8ff68eea98d5a5f0a9

## B-140 · Return To Default Size restores a launch-clamped sidebar   [done]
Issue: #144
Why: Return To Default Size leaves a launch-clamped sidebar at ~349 pt instead of the stored 420 until relaunch; settle together with the regrow item
Accept: Return To Default Size leaves a launch-clamped sidebar at ~349 pt instead of the stored 420 until relaunch; settle together with the regrow item
Source: autopilot polish (B-091)
Done: 8a96bd527eb8cbbd49393a605c6dd899e92b1544, 01b5b5bc0e14068e6131fd52dfad4988acfaec7b

## B-141 · Inject NSApp.isHidden into isLeoWindowShown   [done]
Issue: #145
Why: the hidden branch of TerminalController.isLeoWindowShown reads a global and its real wiring is untested; inject it (DI preference)
Accept: the hidden branch of TerminalController.isLeoWindowShown reads a global and its real wiring is untested; inject it (DI preference)
Source: autopilot polish (B-093)
Done: 8016b94b4fdf5389f14e6cb9c4f9ae921c65494d

## B-142 · Off-screen 500x500 window on folder-open   [done]
Issue: #146
Why: B-093 verify: an untitled 500x500 pixels-only window at (0,550) appears on every folder-open path (cold or running); likely pre-existing — find and remove it
Accept: B-093 verify: an untitled 500x500 pixels-only window at (0,550) appears on every folder-open path (cold or running); likely pre-existing — find and remove it
Source: autopilot polish (B-093)
Done: be6f60ff7d5c34ca89f927f91585f89c986bb979, ff8302d491aacba3152dffafb175ecbd6980e231, 16f07b69226415cdf1cbd0746277600f51cd50d3

## B-143 · Replaced launch window lingers in the window list   [done]
Issue: #147
Why: B-093 verify: a replaced launch window stays off-screen in the CG window list; check whether its controller is ever freed
Accept: B-093 verify: a replaced launch window stays off-screen in the CG window list; check whether its controller is ever freed
Source: autopilot polish (B-093)
Question: runner timed out after 3h — it was in fix round 2 (the lane's last commit is da8d504d4 "keep waking until the window-server window is gone too", plus wip a3fe1df0d). Root cause: a closed window's controller is freed only when the event loop next wakes, so it lingers while Leo is idle; the fixes so far wake the loop until it is freed and make New Tab's undo hold the window weakly. Work kept on autopilot-lane/B-143 (held: shelve refused over untracked generated files). I'd pick: resume next run from this lane on the hard implementer.
Answer: accept your recommendation (resume next run from this lane on the hard implementer)
Done: a4a73ce09 9c35501ff 77664703f abd906443 f84187b50 da8d504d4 a3fe1df0d 349a1f91e 1cae9a57b (merged in 8c1d4370b; 4675 tests). A replaced launch window leaves the CG window list within ~10 s while Leo is idle and its controller is freed: a bounded event-loop wake (0.5 s, ≤10 s, stops once freed) plus the agent toolbar's tracking separator letting go of the split view on close. Decisions D-786, D-809..D-812.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-143-1.png

## B-257 · Agent stays Working while child dispatches run, plus a dispatch tree   [done]
Issue: #256
Why: Unblocks B-051 via the attention.outstanding + Snapshot.dispatches[] contract shipped in leo v0.35.0 (PR #226, spec leo docs/specs/2026-10-06-bridge-observe.md). Serves "never invent a state"
Accept: a scripted turn that starts a dispatch keeps the parent row Working until the child finishes, guarded by a regression test that replays the SSE trace; child dispatches render nested under their parent row via parent_dispatch_id; child rows appear and disappear live
Out: app-side heuristics overriding daemon state; codex/opencode subagent detection
Source: Evan (/feature, 2026-10-07)
Inbox: 20261007T144804725046Z-b671a71b#1
Done: 2026-10-07 · f3371acc7, b044b90ba, 3eb5b6f96, cb1d27825, 9cc9e591c, f9471c174, b7578c893, bdee9f0c6 · D-374, D-375, D-376, D-377, D-378, D-379

## B-258 · Attention badge and notification show the reason   [done]
Issue: #257
Why: "Needs you" is only actionable when it says what for (attention.reason from leo PR #226). Serves "never invent a state"
Accept: a scripted permission prompt shows a "permission" reason with the tool name on the badge and in the notification; question and elicitation each show their own reason; when no reason field is present, current behaviour is unchanged
Out: answering the prompt from leoterm
Source: Evan (/feature, 2026-10-07)
Inbox: 20261007T144804818307Z-97aae0e0#1
Done: 2026-10-07 · d5234d8c6 · D-380, D-381, D-382, D-383, D-384, D-385, D-386, D-387

## B-259 · Agent row shows last-turn preview and usage   [done]
Issue: #258
Why: See what an agent just did and what it cost without attaching (agent_turn_completed + Agent.usage, leo PR #226). Serves "Calm, attention-driven"
Accept: after a scripted turn completes on autopilot-scratch the row shows a one-line preview of that turn; tokens, cost, and context % from Agent.usage appear on the row or inspector; against a daemon whose SSE hello lacks these features nothing new renders and nothing errors
Out: turn history or transcript browsing; usage charts
Source: Evan (/feature, 2026-10-07)
Inbox: 20261007T144804912652Z-653eac6a#1
Done: 2026-10-07 · 9ac97cddb, d8b86348b, 805485afe, 0e1281871, 289cf6751 · D-388, D-389, D-390, D-391, D-392, D-393, D-394, D-395, D-396

## B-260 · Show the tool an agent is running right now   [done]
Issue: #259
Why: Glanceable answer to what a working agent is busy with (current_action kind "tool", leo PR #226)
Accept: during a scripted tool call the row shows the tool name; it clears when the call ends; other action kinds keep today's display
Out: tool arguments or output
Source: Evan (/feature, 2026-10-07)
Inbox: 20261007T144805010219Z-54b3b801#1
Done: 2026-10-07 · aed36d0e4, 3918fe77b, 42ec95252, 53588d623 · D-397, D-398, D-399, D-400, D-401, D-402, D-403

## B-261 · Compaction indicator   [done]
Issue: #260
Why: Explains a pause and a context reset (agent_compaction events, leo PR #226)
Accept: an agent_compaction start event shows a compacting state on the row that clears on the end event; context % updates afterwards
Out: triggering compaction (covered by the prompt box and controls item)
Source: Evan (/feature, 2026-10-07)
Inbox: 20261007T144805108862Z-f2956aed#1
Done: 2026-10-07 · 764ca502e, 65f17bdd6, 3bd472715, 45a514047, 22974d826, 2ba42eec2, c00970de9 · D-404, D-405, D-406, D-407, D-408, D-409, D-410

## B-262 · Prompt box and interrupt, compact, and clear controls   [done]
Issue: #261
Why: Drive an agent without attaching or typing into tmux (operator-only POST /api/v1/agents/{name}/{message,interrupt,compact,clear}, leo PR #226)
Accept: sending from the box POSTs .../message and the turn appears on the agent; interrupt, compact, and clear buttons hit their endpoints, with clear behind a confirmation; a 401/403 for a non-operator token shows an inline error and disables the controls
Out: attachments; rich multi-line editing; offline message queueing
Source: Evan (/feature, 2026-10-07)
Inbox: 20261007T144805204560Z-7cda212b#1
Done: 2026-10-07 · 35d7d0d09, 376d64bda, d468aab19, 7d407fbc9, 9a842321d, d4c20098f, a2e437d3f, 0993d3fe2, e2af1370d · D-411, D-412, D-413, D-414, D-415, D-416, D-417, D-418, D-419, D-420, D-421

## B-235 · SFTP rejection diagnostic with invalid UTF-8 suffix   [done]
Issue: #240
Why: Final B-233 security review: invalid or truncated UTF-8 suffix can suppress an earlier complete canonical rejection line; safe failure but fallback may be missed.
Accept: A complete canonical rejection line is recognized despite invalid UTF-8 in a later suffix; truncated noncanonical lines still never trigger fallback; regression tests.
Source: autopilot polish (B-233)
Done: 82c63cac9, 8f35fa1e1 (merge 12530adbb)

## B-144 · Launch-placeholder test cleanup closes pending windows   [done]
Issue: #148
Why: LeoLaunchPlaceholderIntegrationTests close() (:90,100-101) only closes visible windows; also close windows whose controller has leoIsAwaitingPresentation, and fold the trait's duplicated MainActor.run restore into one helper
Accept: LeoLaunchPlaceholderIntegrationTests close() (:90,100-101) only closes visible windows; also close windows whose controller has leoIsAwaitingPresentation, and fold the trait's duplicated MainActor.run restore into one helper
Source: autopilot polish (B-094)
Done: 87bc874aa (merge 8b7625f4d)

## B-270 · Dispatch placement never applied to rows attached before hello   [done]
Issue: #264
Type: bug
Report: Dispatch placement never takes effect for rows attached before the daemon hello. The app adds `--dispatch-placement background` to `leo agent attach` only when hostFeatures already has `attach_dispatch_placement` (LeoDaemonFeatures.swift:34, read at build time in LeoRuntime.swift:162), but launch-restored rows attach before hello arrives (race noted at LeoAttachCoordinator.swift:50, pinned by LeoDaemonFeaturesScopeTests.swift:30), and the attach command is fixed for the surface's lifetime — live-pool reveal and close/reopen reuse the surface, so the flag is never applied. The daemon counts an unregistered client as the default `pane`, which outranks background, so every leo_dispatch from that agent opens a tmux pane/window. Observed 2026-10-08 on leo-v0.10.0 + daemon 0.41.0 over SSH to Dionysus: after closing/reopening the leoterm row the only tmux client on leo-leoterm still predated the reopen, and a probe dispatch opened a window. Fix: when hello first advertises `attach_dispatch_placement` for a host, re-attach that host's surfaces that were attached without the flag (preserving selection/scroll), rather than delaying the first attach.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: Evan (/issue, 2026-10-08)
Inbox: 20261008T224810716919Z-9e7de099#1
Done: 68b0e2647 1e270c780 b6a403d47 eb8a4d622 697e2e580 bb34cabbf. Pre-hello attaches re-attach once hello advertises attach_dispatch_placement; hidden unflagged surfaces are released. Repro test failed red before the fix; concurrency review clean; GUI: one tmux client, stable across row switches (the race itself isn't hand-reproducible). Decisions D-430–D-436.

## B-271 · Dispatch rows whose viewer sits in the parent's tmux session can't be clicked   [done]
Issue: #265
Type: bug
Report: Top-level dispatch rows whose viewer opened inside the parent agent's own tmux session (e.g. ap-B-204 at leo-leoterm:2, placed there because no attached client registered background placement) can't be clicked, while nested dispatches that opened in the leo-dispatch session (B-204-impl) can. Observed 2026-10-08 alongside the dispatch-placement-before-hello bug. Confirm these rows become clickable once that placement fix lands; if a dispatch viewer can still end up in the parent's session, clicking its row should focus that window instead of doing nothing.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: Evan (/issue, 2026-10-08)
Inbox: 20261008T225539342143Z-d97ea80f#1
Done: c13b9cca0 b106a7255 cf288ce6e. Dispatch rows viewed in the caller's tmux session are clickable: a click focuses that pane (local or over ssh) and shows the parent; older daemons and headless runs stay inert. Repro tests failed red first; security review clean; 2373 tests green. Not visually verified (needs a scratch dispatch viewed in its caller's session). Decisions D-437–D-445.

## B-275 · Tighten sidebar row spacing and grouping   [done]
Issue: #269
Why: P1 Mac-native polish; since leo-v0.11.0 the List's default row insets put 22pt dispatch rows about 32pt apart, the same rhythm as agent rows, so an agent's dispatch tree doesn't read as one group and the sidebar looks loose
Accept: dispatch rows sit no more than 24pt apart; an agent and its dispatches read as one block (agent to first dispatch and dispatch to dispatch gaps clearly smaller than last dispatch to next agent); dispatch names line up in one column per depth, so a long chip like "implement.hard" no longer pushes its name right (fixed-width chip or shortened role is fine); agent rows keep their current height and the tree guides still connect at the new spacing; verified by a native-pixel screenshot of a real sidebar with nested dispatches
Out: colour changes; any change to the pill or the content of line 2
Source: Evan (/feature, 2026-10-09)
Inbox: 20261010T015729666059Z-4957c43e#1
Done: 88e7542ca aad8fc01a 925d739dc 7568259cd 78b1d8c62. Dispatch rows on a 24pt pitch; agent→first dispatch 16pt, last dispatch→next agent 34pt; names aligned per depth (x=109/121/133) via a fixed-width role-family chip column; guides continuous. Measured at native pixels on the debug app with an autopilot-scratch fixture; 2388 tests green. Not checked on screen: single-dispatch group, selected taller last-dispatch highlight, Terminals row pitch. Decisions D-446–D-449.

## B-274 · Files pane and browser belong to the sidebar row   [done]
Issue: #266
Why: P6 the sidebar is the navigation; each row is a self-contained workspace, so switching rows switches its files too. Prerequisite for "Surfaced files open automatically as editor tabs".
Accept: open a file in agent A's row, switch to B, and B shows its own pane state, not A's file; switch back to A and the file is still open with scroll, selection and unsaved edits; each row's file browser is rooted at its agent's workspace and keeps its own folder expansion; closing or removing a row closes its pane, asking first if there are unsaved changes
Out: persisting pane state across app relaunch; sharing one open file between rows
Source: Evan (/feature, 2026-10-09)
Inbox: 20261010T010641885678Z-74116747#1
Done: 6088d65ac d39e7be52 1696c2884 2424c1399 110e9cc1a 09556f8c2 03be4a524 c802f0961 6a52d680b. Editor and browser panes are per row (per window): switching rows swaps the pane, switching back restores file, selection and unsaved edits; pool eviction never closes a pane; closing/deleting a row asks about dirty panes. 2411 tests green; general review full + fix delta clean. Not visually verified: Agents ▸ Browse Agent Files menu path, per-row browser roots across two agents, scroll position, row-exit and Delete Agent prompts (tests only). Decisions D-450–D-457.

## B-273 · Surfaced files open automatically as editor tabs   [done]
Issue: #267
Why: P4 everything through Leo; per-row file panes make auto-open safe (it never takes over the row on screen). Supersedes D-088. Builds after "Files pane and browser belong to the sidebar row".
Accept: a file surfaced by agent A opens as a tab in A's editor pane (pane created if needed) without moving keyboard focus out of the terminal; several surfaced files give one tab each, newest selected, and re-surfacing an open file selects its tab; if A isn't the row on screen the file opens in A's pane in the background and the row badge stays until A is viewed; tabs switch and close by keyboard and menu, and closing a tab with unsaved changes asks first
Out: tabs for terminals; dragging tabs between rows
Source: Evan (/feature, 2026-10-09)
Inbox: 20261010T010641687863Z-75c4bfe3#1
Done: 6889ede49 5fe5700d3 cf7c6da40 ca2134002 43fe062d4 d2503608d. Surfaced files auto-open as tabs in the agent's row pane, in the background without taking focus; newest selected, re-surface selects the existing tab; badge stays until the agent is viewed; tabs switch/close by keyboard (⇧⌘]/⇧⌘[, ⌘W) and menu; dirty close asks. Supersedes D-088. 2448 tests green; concurrency review full + fix delta clean. GUI at final tip partial: surfaced-path tab opening seen only at the previous tip 04c73c6c3. Decisions D-458–D-467.

## B-272 · Live dispatch placement (leo v0.42.0 `dispatch_placement_live`)   [done]
Issue: #268
Why: Leo v0.42.0 moves dispatch viewers between background and visible when the session's effective placement flips, so dispatches started while Leo Term was closed stop cluttering the agent's terminal. The app must understand the new viewer state so dispatch rows stay correct and clickable. Serves "Everything through Leo" and "Calm, attention-driven".
Accept: Decode the new `viewer_kind: "background"` (unknown kinds still degrade safely); dispatch rows update when a viewer moves (no stale "pane"/"window" target, no duplicate rows), and clicking a row attaches to wherever the viewer now lives; gated on hello `dispatch_placement_live` with today's behaviour otherwise; fixture-driven tests that replay a viewer moving background→visible→background; screenshot from the isolated debug build. Contract (leo, 2026-10-08): moves only on a background↔visible flip held for two 1 s polls; pane↔window changes don't move; nothing moves with no attached clients; pane ids preserved; viewers the user moved elsewhere are pinned and left alone; headless watch-viewer windows aren't moved in this release.
Out: Moving viewers from the app side; changing the leo daemon; Codex/opencode-specific handling.
Source: Evan (/feature, 2026-10-08)
Inbox: 20261008T230654542333Z-65d6632f#1
Done: 369d46814 24a726eb2 17ca28cda 1d830b041 1044f57a3. Decodes hello dispatch_placement_live and a lenient viewer_kind; under the feature a viewer moving background↔visible updates its row in place (no stale target, no duplicate) and clicks follow attachable/tmux_target; replay tests through socket, feed and model; DEBUG fixture dispatch_moves. 2460 tests green; general review clean. Note: leo /api/v1 doesn't carry viewer_kind today (moves arrive as attachable flips), so the decode is forward-compatible. Decisions D-468–D-471.

## B-145 · File ▸ New Window and ⌘N skip the palette flash   [done]
Issue: #149
Why: File ▸ New Window while a start-screen window is key, and ⌘N (ghosttyNewWindow) from a terminal with content, still route through leoRouteNewWindow and the palette (TerminalController.swift:1638-1642); swap to the bare start screen like B-095, and document the Dock right-click New Window in AppDelegate.newWindow's doc comment
Accept: File ▸ New Window while a start-screen window is key, and ⌘N (ghosttyNewWindow) from a terminal with content, still route through leoRouteNewWindow and the palette (TerminalController.swift:1638-1642); swap to the bare start screen like B-095, and document the Dock right-click New Window in AppDelegate.newWindow's doc comment
Source: autopilot polish (B-095)
Done: d7526727d 2ba5a4095 10846c005 f54dc54a7 3fec568ca. File ▸ New Window and ⌘N open the bare start screen with no palette flash; inherited font size is held for the first terminal opened from it. Decisions D-472–D-473.

## B-147 · Rebuild the shared autopilot xcframework after B-098   [done]
Issue: #151
Why: B-098 changed src/global.zig; .git/autopilot/shared/GhosttyKit.xcframework + zig-out were built at B-072, so lanes that symlink them per verify.md run a stale libghostty; rebuild and update verify.md's note
Accept: B-098 changed src/global.zig; .git/autopilot/shared/GhosttyKit.xcframework + zig-out were built at B-072, so lanes that symlink them per verify.md run a stale libghostty; rebuild and update verify.md's note
Source: autopilot polish (B-098)
Done: no code change — shared GhosttyKit.xcframework + zig-out rebuilt 2026-10-01 17:45 from 708717ded (ghostty-internal.a newer than last src/ commit 6b44c1a22); old copies moved to ~/.Trash; suite 1962 green through the symlinks (implementer and verifier); verify.md note updated. Lane cleared on autopilot-shelved/B-147 (untracked scratch only).

## B-146 · Environ comment wording   [done]
Issue: #150
Why: src/global.zig:309: say "environ_initialized stays set" only matters if the I/O side scanned before the sync; macos/Sources/App/main.swift:34-38: the probe runs after ghostty_cli_try_action too ("after init, before NSApplicationMain")
Accept: src/global.zig:309: say "environ_initialized stays set" only matters if the I/O side scanned before the sync; macos/Sources/App/main.swift:34-38: the probe runs after ghostty_cli_try_action too ("after init, before NSApplicationMain")
Source: autopilot polish (B-098)
Done: e8703c447 c3bfaf7de. Clarified the environ_initialized comment in src/global.zig and the startup-probe timing comment in main.swift.

## B-279 · Drag files out of the workspace browser to Finder   [done]
Issue: #270
Why: Copy an agent's files to the Mac by dragging them out of the browser, locally and over SFTP — P4 Everything through Leo, P3 Local = remote. Companion to B-232 (drop-in).
Accept: dragging one or more files from the workspace browser to Finder/Desktop copies them there via both local and SFTP backends (tested, using file promises so remote files download on drop); a name clash at the destination never silently overwrites; a failed or lost-connection download is shown plainly and leaves no partial file (tested); screenshot of a drag-out from the isolated debug build
Out: folder/recursive drags; dragging from the editor pane or terminal; progress UI beyond a simple in-flight indicator; drag between two agents' browsers
Source: Evan (/feature, 2026-10-10)
Inbox: 20261010T162941688152Z-3972108f#2
Done: 1a4fe1dfb 99a83cb7d f56135c2f 0d2466208 f5169647b 0a900346a de3d4b257

## B-283 · Named environments: pick at spawn, change on a live agent, show on the row   [done]
Issue: #272
Why: leo PR #251 adds named, composable environments (e.g. a second Claude or Codex account) — P4 Everything through Leo, P3 Local = remote. Order matters (later names win), values can hold secrets.
Accept: Gated on the daemon advertising `agent_environments`; older daemons show nothing new (tested). The spawn sheet has an ordered Environments list (add from GET /api/v1/environments names (shown alphabetically; list order is the user's), remove, reorder by drag and keyboard) prefilled from the template's default `environments`, sent as `environments` on spawn (tested). A live agent gets a "Set Environments" submenu right next to "Set Template", in both the right-click row menu and the Agent menu, built the same way as the template submenu (LeoAgentMenuActions: Loading…/Unavailable placeholders, generation guard): one item per configured name with a checkmark on the effective ones (toggling on appends to the end, off removes), then "Edit Order…" (opens the same ordered editor as the spawn sheet) and "Reset to Template Default" (empty list). Every change confirms that the agent restarts and resumes, then POSTs to /api/v1/agents/{name}/environments (tested). The row shows the effective names quietly (subtitle/tooltip, override only — no badge or motion), and an `environment_error` shows as a plain warning on the row (tested). Spawn/change errors (unknown_environment, persistent_task, harness_mismatch, other) show the daemon's message plainly (tested). Env values never appear anywhere. Works identically over the SSH tunnel. All decoding of the new fields lives in one place so final field names from the PR are a one-line change; built against a DEBUG fixture; screenshots of the spawn sheet, the change sheet and a row with an override and with an error, from the isolated debug build
Out: editing environment definitions or values in the app; showing values; any change to ~/.leo/agents/leo; requiring the PR to be merged (fixture-first)
Source: Evan (in-session, 2026-10-10)
Note: FINAL contract (leo, PR #251, 2026-10-10; unmerged — fixture-first). All responses use the {ok, data} envelope; errors {"ok":false,"error":"...","code":"..."}. Capability `agent_environments`. GET /api/v1/environments → data: [{"name":...}] sorted alphabetically (names only). GET /api/v1/templates → data: [{name, harness, model, environments:[...]}]; `environments` is [] when the template sets none (defaults.environments then applies — the effective list for a spawned agent comes from the daemon). Agents in GET /api/v1/state and `agent_spawned` events carry `environments` (effective ordered names), `environments_source` ("override"|"default"), `environment_error` (string|null, also on live agents; only checks for names deleted from config). POST /api/v1/agents/spawn (plural `agents`) takes `environments: [...]`. POST /api/v1/agents/{name}/environments with {"environments":[...]}; empty clears the override; restarts + resumes. Both POSTs are operator-token only (agent token → 403; show plainly). Errors 400: unknown_environment, invalid_environments, unknown_template, invalid_name, config_unavailable; 409: persistent_task, harness_mismatch; known gap: worktree spawn with unknown template returns 500 — show the message for any code. Events: set-environment emits `agent_state_changed` with environments (always, [] when cleared), environments_source, environment_error (always, explicit null when resolved); ordinary lifecycle `agent_state_changed` during the restart omits them — absent means UNCHANGED, never cleared (tested).
Done: 4b00e6f6d dd546ac5d bc5915c15 dcd9e72e3 1f2d010f2 b21332672

## B-287 · Ctrl+C doesn't stop the running process in terminals   [done]
Issue: #275
Type: bug
Report: ctrl+c to stop the process in terminals doesnt work
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-10)
Inbox: 20261010T223045852685Z-29c67160#1
Done: a7af5783e fcca77097 db524cb88
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-287-1.png

## B-288 · Subagent panes disable text and mouse/touch input   [done]
Issue: #276
Type: bug
Report: we shouldnt disable text and mouse/touch input in subagents
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-10)
Inbox: 20261010T224938538316Z-fae1243d#1
Update (2026-10-11): leo v0.47.0 ships `leo dispatch attach --rw` (PR #264), meeting the condition in the owner's D-518 answer. Evan dropped the feature-flag gate: the flag itself is the opt-in and the default stays read-only. Older leo builds, and `--host` remotes older than 0.47.0, reject `--rw`, so the app must fall back to read-only cleanly. Typed input marks the run `steered`. The local leo on Dionysus is still 0.45.0: never upgrade, restart or update it during verification; prove the behaviour with tests against a fake CLI, and say plainly if it isn't visually verified.
Done: a3124af94 f49851a6b e761f7315 e6a268490
Verified: not visually verified — no safe scratch dispatch target (the debug app uses the real daemon); read-write proven by fake-CLI tests; local leo 0.45.0 untouched

## B-278 · File pane previews images, GIFs, video, Markdown and PDFs   [done]
Issue: #271
Why: Surfaced or browsed media and docs render properly in the pane instead of as text or an error — P4 Everything through Leo, P3 Local = remote. Markdown renders natively (AttributedString + custom block layout); a sandboxed, non-networked WKWebView is allowed only as a logged fallback if native can't do tables/code blocks (P1).
Accept: PNG/JPEG/HEIC/WebP/SVG render fit-to-pane with zoom to actual size and animated GIFs animate, local and over SFTP (tested); MP4/MOV/M4V play with native AVKit controls local and over SFTP (remote fetched to a temp cache first); Markdown opens rendered with a Rendered/Raw toggle (shortcut + menu item), Raw is the existing editable text view and edits show when switching back; PDFs and unknown binaries get a Quick Look preview or a plain "Can't preview <type>" state with Reveal/Download, never garbled text — screenshot of each from the isolated debug build
Out: Image/video editing; a Markdown editor beyond today's raw text editor (no WYSIWYG or live side-by-side preview); audio; Office docs beyond Quick Look; streaming video over SFTP without downloading it first; raising the 20 MB text cap
Source: Evan (/feature, 2026-10-10)
Inbox: 20261010T162821667038Z-51a07466#1
Done: 2d3e3bd9a 391fa318f 6d8271036 4f94b0f49 c37656a84 809539964 73742165a 9c0b258b6 4990c5ddb 9db0be99d 7d40b7cd1 3a8b6eef3 a08d5579d
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-278-1.png

## B-148 · Sidebar list stays mounted in No Agents/Loading/Failed with terminals   [done]
Issue: #152
Why: the onAppear remount race is still reachable in those states with terminals and a filter (LeoSidebarView.swift:216); keep the list mounted when terminal rows exist; fix the doc comments that say only the first list uses onAppear (LeoSidebarView.swift:214, LeoTerminalRowReveal.swift:12)
Accept: the onAppear remount race is still reachable in those states with terminals and a filter (LeoSidebarView.swift:216); keep the list mounted when terminal rows exist; fix the doc comments that say only the first list uses onAppear (LeoSidebarView.swift:214, LeoTerminalRowReveal.swift:12)
Source: autopilot polish (B-099)
Done: fe8fafa9e
Verified: not visually verified — GUI skipped: state only reachable via the real daemon; suite 2693 green

## B-149 · Reveal the selected row after AppKit layout   [done]
Issue: #153
Why: Loading→connected leaves the row partly cut off ~7/60 (pre-existing); order the reveal after layout
Accept: Loading→connected leaves the row partly cut off ~7/60 (pre-existing); order the reveal after layout
Source: autopilot polish (B-099)
Done: 72b2ac2ec f82fb40a3 66c0bd071
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-149-2.png (test aRowRevealedAtTheBottomStaysWhollyOnScreenWhenTheAgentsGo + window shots (section collapse); suite 2694/0 on b45451b9e)

## B-150 · B-099 scroll test hardening   [done]
Issue: #154
Why: loading test: assert rect(ofRow:).intersects(visibleRect) with a minY == 0 precondition; test the agents-going listsAgents direction; replace settledTable's 3 s first-population poll with a signal
Accept: loading test: assert rect(ofRow:).intersects(visibleRect) with a minY == 0 precondition; test the agents-going listsAgents direction; replace settledTable's 3 s first-population poll with a signal
Source: autopilot polish (B-099)
Done: d9613e1e5
Verified: not visually verified — test-only diff (LeoSidebarTerminalScrollTests); suite 2694/0 on b7a0a923d, swiftlint clean

## B-151 · B-100 pane layout test measures from the window top   [done]
Issue: #155
Why: assert the side-pane close glyph's midY is within 1 pt of topInset + headerRowHeight/2 below the window top; the B-074 sidebar bound (gap 9–16 pt) ties the panes to the window edge only indirectly
Accept: assert the side-pane close glyph's midY is within 1 pt of topInset + headerRowHeight/2 below the window top; the B-074 sidebar bound (gap 9–16 pt) ties the panes to the window edge only indirectly
Source: autopilot polish (B-100)
Done: 25683e703
Verified: not visually verified — test-only (+9 lines LeoSidePaneTitlebarStyleTests); perturbing the expected centre by 3 pt made both panes fail; suite 2694/0, swiftlint clean

## B-152 · headerRowHeight is a minimum, not a height   [done]
Issue: #156
Why: LeoSidebarHeader uses .frame(minHeight: headerRowHeight), so the sidebar row can grow and move its centre while the side panes stay at 18 pt; use .frame(height:) or rename it headerRowMinHeight
Accept: LeoSidebarHeader uses .frame(minHeight: headerRowHeight), so the sidebar row can grow and move its centre while the side panes stay at 18 pt; use .frame(height:) or rename it headerRowMinHeight
Source: autopilot polish (B-100)
Done: 90ce52cf3
Verified: not visually verified — headerRowHoldsItsHeightAroundATallAccessory red before, green after; suite 2696/0, swiftlint clean; no visual change expected

## B-153 · Header centres differ by 1–1.5 px in hidden style   [done]
Issue: #157
Why: B-100 shot: browser close ≈17, editor ≈18, sidebar + ≈18.5 px; align them exactly
Accept: B-100 shot: browser close ≈17, editor ≈18, sidebar + ≈18.5 px; align them exactly
Source: autopilot polish (B-100)
Done: c670650c9
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-153-7.png (test at 0.5 pt from the window top (red 1.0 pt spread → 0); GUI 1x: +, browser close and editor close within 0.32 pt; suite 2696/0)

## B-297 · Mac CI focus suites fail when the runner window can't become key   [done]
Issue: #282
Type: bug
Report: Mac CI (Leo CI test-macos) fails on and off with 17 issues in 4 keyboard-focus suites: GhosttyAttachContentHostFocusTests (:85 focusChanged), LeoContentFocusTests (:142/:167 panel.isKeyWindow), LeoSidebarReturnKeyTests (:117 isKey, 12 issues) and LeoTerminalControlCTests (isKeyWindow && firstResponder). The same 17 failures appear on main 60e80df75 (run on 2026-10-11) and 86e53dc7f (run 38243981954), while 01e0ac9bd passed, so the cause is the runner's window state (it can't become key when the screen is locked or another app is in front), not code. They fail locally in a non-frontmost agent session too. Fix: make these suites reliable. Either skip them with a clear reason when the app can't become key/active, or make the test host reliably get key-window status on the self-hosted runner. Don't weaken the assertions when focus is actually available. Accept: 3 consecutive Leo CI runs on main pass with no focus-suite failures, and when focus isn't available the suites report skipped with a reason, not failed.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-25)
Inbox: 20261012T164107273433Z-4b0cdde2#1
Done: 87fefad56 6c08efddd 1ed53253b ceae35203 95a4c1193 961b4874d
Verified: not visually verified — no UI change (tests and CI scripts only); full suite 3592 tests pass; CI acceptance (3 green main runs) only checkable after merge

## B-298 · iOS: adopt LeoChatUnreadCounts in ChatList   [done]
Issue: #283
Why: one unread rule for both apps; shared logic lives in LeoKit (Mac/iOS parity rule in AGENTS.md). Spec: docs/superpowers/specs/2026-10-13-mac-chat-unread-badge.md
Accept: ChatList unread comes from LeoKit's LeoChatUnreadCounts (seeded from threads(), counts agent messages only, cleared on read); existing ChatListTests still pass; chat list row badges and the Chats tab badge look the same as now
Out: any iOS UI change; auto-open on iOS
Source: owner (/feature, 2026-10-25)
Inbox: 20261013T181025588654Z-dca5aa50#1
Done: 1c93f4ab7
Verified: not visually verified — logic swap behind unchanged UI; iOS swift test 328/328, Mac suite 3592/3592

## B-154 · Titled styles: browser header close glyph tight under the titlebar   [done]
Issue: #158
Why: B-100 verify: in titled styles the workspace-browser header's close glyph sits about 3 pt under the titlebar
Accept: B-100 verify: in titled styles the workspace-browser header's close glyph sits about 3 pt under the titlebar
Update (2026-10-11): run stopped mid-build; one unreviewed, unverified commit 719b7b14d is on autopilot-shelved/B-154 for reference. Next run starts it fresh.
Source: autopilot polish (B-100)
Done: b013eb120
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-154-1.png

## B-155 · LeoLaunchFocusTests #require message wording   [done]
Issue: #159
Why: LeoLaunchFocusTests.swift:60 says "wasn't built when the loop was rebuilt" but the check runs one turn after the rebuild; reword to "doesn't exist after the rebuild turn"
Accept: LeoLaunchFocusTests.swift:60 says "wasn't built when the loop was rebuilt" but the check runs one turn after the rebuild; reword to "doesn't exist after the rebuild turn"
Source: autopilot polish (B-101)
Done: 0bef9d921
Verified: not visually verified — test message string only; suite 3592/3592

## B-156 · waitForSearchField counts turns instead of sleeping   [done]
Issue: #160
Why: LeoLaunchFocusTests.swift:110-117 still polls with Task.sleep(20ms); D-178/D-254 prefer nextMainTurn() turn counting
Accept: LeoLaunchFocusTests.swift:110-117 still polls with Task.sleep(20ms); D-178/D-254 prefer nextMainTurn() turn counting
Source: autopilot polish (B-101)
Done: fc5794270
Verified: not visually verified — test helper only; LeoLaunchFocusTests green in every run

## B-157 · Rebuild the key view loop after a sidebar or pane toggle   [done]
Issue: #161
Why: while the window stays key, Tab uses the old loop after a sidebar/pane toggle until the window becomes key again (documented in B-101's comment); rebuild it on toggle
Accept: while the window stays key, Tab uses the old loop after a sidebar/pane toggle until the window becomes key again (documented in B-101's comment); rebuild it on toggle
Source: autopilot polish (B-101)
Done: b897a09a4 de1ada5f1
Verified: not visually verified — debug window never became key so Tab couldn't be sent; 3 B-157 Tab unit tests pass (row-switch test red before fix)

## B-304 · iOS Machines screen (recording attached): Idk how I got to this state…   [done]
Issue: #286
Type: bug
Report: iOS Machines screen (recording attached): Idk how I got to this state but tapping does nothing and there's a weird animation on the stats. [Recording: tapping the Dionysus row highlights it but never opens the machine; the CPU/MEM/DSK gauges jump and the CPU gauge flips blue→red between refreshes.]
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-26)
Inbox: 20261025T213107017865Z-399ff898#1
Attachments: .autopilot/bugs/B-304/30ca6815-ScreenRecording_10-25-2026_17-28-47_1.mp4
Done: af11697d3 f95863101
Verified: not visually verified — verify.md has no iOS simulator/fixture-daemon recipe; iOS LeoTests 58, LeoFeatures 328, LeoKit 783 pass

## B-306 · Agent browser: browser_navigate on an agent with no open tab fails…   [done]
Issue: #287
Type: bug
Report: Agent browser: browser_navigate on an agent with no open tab fails with `no_such_tab: ... call browser_tab_new` — it should open a tab and navigate (agents recover, but it costs a round trip). Seen in the 2026-10-26 E2E (docs/plans/2026-10-26-agent-browser-evidence/). Code: LeoKit AgentBrowser/LeoBrowserExecutor. Mac only (iOS executor not built yet).
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-26)
Inbox: 20261026T234352214275Z-86d339aa#1
Done: d68b95646
Verified: not visually verified — no UI change; LeoBrowserExecutorTests 35/35, full app suite 3776 green

## B-307 · Agent browser: Leo's browser_* tools (mcp__leo__browser_*) can be…   [done]
Issue: #288
Type: bug
Report: Agent browser: Leo's browser_* tools (mcp__leo__browser_*) can be confused with Playwright MCP's mcp__playwright__browser_* tools in Claude agents that have both. Make Leo's tool descriptions say clearly that they drive the browser pane in the user's Leo app (shared and watchable, per-agent cookies, remote localhost via the forward); consider whether a rename is worth it (tool names are part of the client-tools wire contract — check fixtures). Code: LeoKit AgentBrowser/LeoBrowserTools. Seen in the 2026-10-26 E2E.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-26)
Inbox: 20261026T234352454197Z-9f614201#1
Done: fd099dc78
Verified: not visually verified — description text only; LeoBrowserToolsTests 9/9, full suite 3776 green, client-tools fixture check passes

## B-308 · when you test there's some clipping here of the elements   [done]
Issue: #289
Type: bug
Report: when you test there's some clipping here of the elements
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-26)
Inbox: 20261026T234542094759Z-2d589a33#1
Attachments: .autopilot/bugs/B-308/1.png
Done: bfb80400f c00363c35
Verified: not visually verified — Peekaboo bridge lacks Screen Recording/Accessibility on the host; layout test (form squeezed to 90/232 pt at 780×600 before the fix) and full suite 3777 pass

## B-309 · theres no spacing between rings stats   [done]
Issue: #290
Type: bug
Report: theres no spacing between rings stats
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-26)
Inbox: 20261026T234616027560Z-f525ae57#1
Attachments: .autopilot/bugs/B-309/2.png
Done: 3efcf97ff
Verified: not visually verified — Peekaboo bridge lacks Screen Recording/Accessibility on the host; two geometry tests + full suite 3779 pass

## B-310 · rings stats also clip (same Rings stats style as "theres no spacing…   [done]
Issue: #291
Type: bug
Report: rings stats also clip (same Rings stats style as "theres no spacing between rings stats", queued just before this — likely one fix)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-26)
Inbox: 20261026T234630732052Z-082e5202#1
Attachments: .autopilot/bugs/B-310/3.png
Done: no code change — fixed by B-309 (3efcf97ff): ring strokes now stay inside their frame (ringsStayInsideTheClusterFrameSoNothingClips)
Verified: not visually verified — test evidence only, see B-309

## B-311 · LeoTerminalControlCTests.controlCInterruptsAShownTerminalRowsProcess…   [blocked]
Issue: #292
Type: bug
Report: LeoTerminalControlCTests.controlCInterruptsAShownTerminalRowsProcess fails deterministically in the full injected macOS suite (CI mode) since the agent-browser merge (04d50cd80) but passes alone and with every merge-added suite; disabled in 812e5a9c4 on fix/ci-after-agent-browser. Findings so far: ⌃C reaches the focused surface, LeoApplication doesn't absorb it, shell alive in the tty foreground pgrp with ISIG on, its INT trap never fires. Unchecked: inherited ignored/blocked SIGINT from an earlier suite. Merge adds no signal-handling code. Root-cause, fix, re-enable the test, and verify ⌃C in a terminal row of the real app.
Update (2026-11-17): retry — land the fix from 893d72b3b, re-enable the test, and verify it on hosted CI (not Dionysus's key-window skip).
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-26)
Inbox: 20261027T012438668718Z-50f1c1ad#1
Question: Needs owner to do: push the B-311 fix (893d72b3b, test re-enabled) to a branch so hosted CI runs the full macOS suite — autopilot cannot push. Reply "B-311: <CI result or next step>" once it has run.
Answer:

## B-158 · Document LeoMenuXib's ignored modifier flags   [done]
Issue: #162
Why: LeoMenuXib.swift:52-56: the live encoder ignores .function/.numericPad/.capsLock; the old exact-.command check was dropped silently — document it
Accept: LeoMenuXib.swift:52-56: the live encoder ignores .function/.numericPad/.capsLock; the old exact-.command check was dropped silently — document it
Source: autopilot polish (B-102)
Done: 94e27ce24
Verified: not visually verified — no UI change (comment only); full suite 3779 pass, swiftlint clean

## B-159 · liveShortcutsDecodeLikeTheXib compares against the xib decoder   [done]
Issue: #163
Why: it compares hard-coded strings rather than the xib decoder's output; add a bare "T" (→ "⇧t") case so the name holds
Accept: it compares hard-coded strings rather than the xib decoder's output; add a bare "T" (→ "⇧t") case so the name holds
Source: autopilot polish (B-102)
Done: f1ba7ff2d
Verified: not visually verified — test-only change; liveShortcutsDecodeLikeTheXib + full suite 3779 pass, swiftlint clean

## B-160 · Live ⌘O check can pass vacuously   [done]
Issue: #164
Why: chooseAgentIsCommandO's live check passes if the live walk returns nothing; assert the walk finds Choose Agent… on "⌘o"
Accept: chooseAgentIsCommandO's live check passes if the live walk returns nothing; assert the walk finds Choose Agent… on "⌘o"
Source: autopilot polish (B-102)
Done: f67a60cbd
Verified: not visually verified — test-only change; full suite 3779 pass, swiftlint clean (new assertion not seen failing)

## B-161 · Retitle signal: wait for a stable measurement   [done]
Issue: #165
Why: the pixel-width retitle signal could pass on a half-laid-out first render; measure until two consecutive turns agree or require titleEnd past icon+gap; it also depends on "vim notes.md" drawing wider than "Terminal" (fragile if fonts or the fixture change)
Accept: the pixel-width retitle signal could pass on a half-laid-out first render; measure until two consecutive turns agree or require titleEnd past icon+gap; it also depends on "vim notes.md" drawing wider than "Terminal" (fragile if fonts or the fixture change)
Source: autopilot polish (B-103)
Done: 60baa7fe7
Verified: not visually verified — test-only change; full suite 3779 pass, swiftlint clean

## B-162 · turns(limit:until:) stops when the condition holds and gets a clearer name   [done]
Issue: #166
Why: it keeps evaluating condition() after it turns true (up to ~50 extra renders) — use a while loop; rename to e.g. turnsUntil(_:limit:) to avoid confusion with afterPendingUpdates' turns:
Accept: it keeps evaluating condition() after it turns true (up to ~50 extra renders) — use a while loop; rename to e.g. turnsUntil(_:limit:) to avoid confusion with afterPendingUpdates' turns:
Source: autopilot polish (B-103)
Done: 1a883ba23
Verified: not visually verified — test helpers only; full suite 3779 pass, swiftlint clean

## B-163 · Drop remaining project-history comments in LeoSidebarTerminalScrollTests   [done]
Issue: #167
Why: :256 ("before B-081"), :390 ("only wait on time (B-099)") and the retitle test's "B-078 (D-130)" opener: keep IDs as labels, drop the history
Accept: :256 ("before B-081"), :390 ("only wait on time (B-099)") and the retitle test's "B-078 (D-130)" opener: keep IDs as labels, drop the history
Source: autopilot polish (B-103)
Done: fa90acd7e
Verified: not visually verified — test comments only; full suite 3779 pass, swiftlint clean

## B-164 · F-key config rebinds reach menu items and hints   [done]
Issue: #168
Why: map GHOSTTY_KEY_F1…F25 in Ghostty.keyToEquivalent / keyboardShortcut(for:) so a binding like super+f1=new_tab shows on the menu item and the start-screen hint (B-104 left it: upstream drops F-keys)
Accept: map GHOSTTY_KEY_F1…F25 in Ghostty.keyToEquivalent / keyboardShortcut(for:) so a binding like super+f1=new_tab shows on the menu item and the start-screen hint (B-104 left it: upstream drops F-keys)
Source: autopilot polish (B-104)
Done: 01c0243c0 0cc082de2
Verified: not visually verified — Peekaboo bridge lacks Screen Recording/Accessibility on the host; mapping/spelling/.function tests + full suite 3781 pass

## B-165 · Shortcut hint test helper takes a reconnect: parameter   [done]
Issue: #169
Why: LeoShortcutHintsTests.swift:351 passes the Reconnect item through the chooseAgent: parameter; give it its own parameter
Accept: LeoShortcutHintsTests.swift:351 passes the Reconnect item through the chooseAgent: parameter; give it its own parameter
Source: autopilot polish (B-104)
Done: ebc8985de
Verified: not visually verified — test-only change; full suite 3781 pass, swiftlint clean

## B-166 · LEO_FORCE_DISCONNECTED sometimes doesn't arm on first launch   [done]
Issue: #170
Why: B-104 verify: the DEBUG fixture didn't take effect on the first launch; a relaunch worked — possible arming race
Accept: B-104 verify: the DEBUG fixture didn't take effect on the first launch; a relaunch worked — possible arming race
Source: autopilot polish (B-104)
Done: 2f77976dc 3b815fb29
Verified: not visually verified — Peekaboo bridge lacks permissions; root-cause test fails before the fix, full suite 3782 pass, 6 cold launches logged the forced disconnect after the generation-1 connect

## B-167 · Pin the Terminals section as non-collapsible   [done]
Issue: #171
Why: LeoSidebarView.swift:304's labels.count + 1 assumes the section is never natively collapsed; if a .sidebar List lets users hide it, last-N rows could include agent rows and land falsely — confirm or add .collapsible(false)
Accept: LeoSidebarView.swift:304's labels.count + 1 assumes the section is never natively collapsed; if a .sidebar List lets users hide it, last-N rows could include agent rows and land falsely — confirm or add .collapsible(false)
Source: autopilot polish (B-105)
Done: 621e3ffa0
Verified: build OK, full suite 3782 tests passed, swiftlint --strict clean at 2fe58b7ff; not visually verified (change only observable on macOS 13; host lacks Screen Recording/Accessibility)

## B-169 · runtests.sh baseline message contradicts verify.md   [done]
Issue: #173
Why: runtests.sh still labels ConfigTests/errorsEmptyForValidConfig "an expected baseline failure"; verify.md says to treat a failure of that test as real (see also B-137)
Accept: runtests.sh still labels ConfigTests/errorsEmptyForValidConfig "an expected baseline failure"; verify.md says to treat a failure of that test as real (see also B-137)
Source: autopilot polish (B-147)
Done: no code change — already satisfied by B-114 (a5e1b3de8), same as B-137.

## B-168 · Drop dead non-flipped branches in LeoTerminalsViewport   [done]
Issue: #172
Why: scrollToTop/unobscuredBounds (LeoTerminalsViewport.swift:68,:78) have untested, unreachable non-flipped branches (NSTableView is flipped) — drop or test them
Accept: scrollToTop/unobscuredBounds (LeoTerminalsViewport.swift:68,:78) have untested, unreachable non-flipped branches (NSTableView is flipped) — drop or test them
Source: autopilot polish (B-105)
Done: 337dcaf5e
Verified: full suite 3782 tests passed, swiftlint clean, LeoTerminalsViewportTests 7/7 at bf8d175fe; no UI change

## B-170 · isOffScreen fails loudly on a bad row index   [done]
Issue: #174
Why: LeoSidebarTerminalScrollTests.swift:543 returns true for a row that doesn't exist, so a bad index would pass the off-screen precondition silently
Accept: LeoSidebarTerminalScrollTests.swift:543 returns true for a row that doesn't exist, so a bad index would pass the off-screen precondition silently
Source: autopilot polish (B-106)
Done: 4762b7290
Verified: full suite 3782 tests passed, swiftlint clean at ebcb01307; Issue.record fires on a bad index (throwaway test); test-only

## B-171 · A focus report after a shell closes could reselect another agent   [done]
Issue: #175
Why: B-106 review (unconfirmed): after the last shell closes and the list lands, a late focus report could reselect a different agent a turn later; pin with a test through the real attach/focus path
Accept: B-106 review (unconfirmed): after the last shell closes and the list lands, a late focus report could reselect a different agent a turn later; pin with a test through the real attach/focus path
Source: autopilot polish (B-106)
Done: 662eb7c63
Verified: new test aFocusReportInFlightWhenTheLastRowClosesDoesNotReselectAnotherAgent; full suite 3783 tests passed, swiftlint clean at 2d2ef1781

## B-318 · command+c doesnt work to copy things out of the chat, you have to…   [done]
Issue: #295
Type: bug
Report: command+c doesnt work to copy things out of the chat, you have to right click
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-27)
Inbox: 20261027T135932581460Z-31f7f211#1
Done: 11755c5d2
Verified: not visually verified — verifier couldn't get chat text on screen in the isolated debug app (build, lint, full suite 3829/0 pass); implementer's isolated run showed ⌘C copying

## B-320 · iOS LeoSettingsScreensTests UI tests fail on main (7 of 10,…   [done]
Issue: #296
Type: bug
Report: iOS LeoSettingsScreensTests UI tests fail on main (7 of 10, reproducible; seen at 62ed29490 and 102f70b6b on iPhone 17 Pro sim iOS 26.5, Xcode 26.5). Line 170 (6 tests: testDirtyTemplateOffersSave, testLeavingADirtyTemplateAsks, testRejectedValueShowsItsInlineError, testStaleSaveShowsTheConflictBanner, testTappingAnywhereOnARowOpensItsEditorOrMenu, testTemplateFormWithEveryFieldType): config.row.<name> never appears within 10s after tapping Templates. Line 108 (testTaskDetailPromptHistoryAndLog): config.field.schedule never appears. Logs: /private/tmp/claude-501/leoperf/integ/
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-27)
Inbox: 20261027T235417179362Z-401b1112#1
Done: bc69fb4d1
Verified: not visually verified — no UI change intended; 10/10 LeoSettingsScreensTests pass on the iPhone 17 Pro sim (7 failed before), full iOS + LeoKit + LeoFeatures suites pass

## B-321 · ios/LeoFeatures/Package.resolved on main is stale; swift test…   [done]
Issue: #297
Type: bug
Report: ios/LeoFeatures/Package.resolved on main is stale; swift test re-resolves it and adds swift-argument-parser. Commit the resolved file.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-27)
Inbox: 20261027T235417232930Z-5234bb5c#1
Question: couldn't reproduce — in ios/LeoFeatures, `swift package resolve` and the full `swift test` (346 tests) leave the committed Package.resolved unchanged, and a from-scratch re-resolve gives the same originHash and pins. The observed rewrite (adds swift-argument-parser, swaps swift-issue-reporting for xctest-dynamic-overlay) looks like a different dependency graph, probably the Xcode app project (ios/project.yml), not SwiftPM in ios/LeoFeatures. Reply "B-321: close" to close it, or "B-321: <exact command, working directory and Xcode/swift versions where the file got rewritten>" to retry. Work kept on autopilot-shelved/B-321.
Answer: close
Done: closed — not reproducible (owner)

## B-322 · Mac test host connects to the production leo daemon socket during…   [done]
Issue: #298
Type: bug
Report: Mac test host connects to the production leo daemon socket during tests (and earlier perf scratch agents posted hook events to the prod daemon on :8370, rejected 401). Tests must use an isolated socket/port.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-27)
Inbox: 20261027T235417266137Z-9e9ee6e4#1
Done: 2f2454a5c e17978ce2
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-322-1.png (no UI change; shows the debug app still reaches its daemon); 5 new LeoLocalDaemonIsolationTests + full suite 3834 pass

## B-324 · Move, copy, and duplicate agents from the Mac and iOS apps   [done]
Issue: #299
Why: Leo's new agent move/copy lets an agent hand off or fork between hosts; doing it from the app keeps that work in Leo ("Everything through Leo", "Local = remote"). Both platforms: request/response and moved_to state live in LeoKit, only UI glue per app.
Accept: Mac — an agent row's context menu and the Agent menu offer Move to ▸ <host>, Copy to ▸ <host>, and Duplicate (copy to the agent's own host), each with a menu item and shortcut per HIG; iOS — the same three actions from the agent row's context menu / swipe and the agent detail screen (UIKit + TCA); each action calls the daemon's move route (mode move/copy, to, optional name) through the existing client, shows the daemon's own error text on failure, and offers Force only when the daemon refuses because the agent is mid-turn; a moved agent's row shows its moved_to host as dormant and can't be started or attached, and a copy appears as a new row once the daemon reports it; LeoKit tests cover the request shape, the mid-turn refusal → Force path, and moved_to decoding; TCA reducer tests on iOS; shots from the isolated Mac debug build and the iOS simulator against a fake daemon.
Out: renaming the copy or choosing its branch beyond an optional name field; progress streaming beyond the daemon's response; any daemon changes.
Question: A live cross-host Move needs a destination host running leo, and the only reachable ones are your real daemons (stop list). Make the one live check a live Duplicate plus the daemon's own refusal of a Move to a `.invalid` host, leaving cross-host success to the tests and the leo-v0.28.0 shots? I'd pick yes ("B-324: go"): the plan also fixes the one gap test-first — a moved agent's row opened in a new window shows a dead Start prompt (LeoSidebarModel+StartPrompt.swift:39-53); 13 of 14 criteria are already met, iOS needs nothing. Work kept on autopilot-shelved/B-324.
Answer: accept your recommendation (yes ("B-324: go"): the plan also fixes the one gap test-first — a moved agent's row opened in a new window shows a dead Start prompt (LeoSidebarModel+StartPrompt.swift:39-53); 13 of 14 criteria are already met, iOS needs nothing)
Source: owner (/feature, 2026-10-27)
Inbox: 20261028T004216695906Z-63ec4cf1#1
Done: b1761eee4 3e62f1bbb (moved row never asks to start; chat bar offers no Start for a moved agent; live Duplicate + daemon refusal of a .invalid Move verified per D-990; LeoKit 53 + iOS 29 move tests pass). Decisions D-990, D-994..D-996.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-324-2.png
Reviewed: accepted 2026-11-24 — b127fba37f1e

## B-172 · Drain pending reconciles before a sidebar click selects   [done]
Issue: #176
Why: a sidebar click queued just before the row's pane closes runs ahead of the drain hop, selects nil, and leaves the adopted row unselected; drain in showTerminal or isOpen/selectShownTerminal (B-107 concurrency review)
Accept: a sidebar click queued just before the row's pane closes runs ahead of the drain hop, selects nil, and leaves the adopted row unselected; drain in showTerminal or isOpen/selectShownTerminal (B-107 concurrency review)
Source: autopilot polish (B-107)
Done: 80a983924 4c15f0a6b
Verified: not visually verified — same-runloop click/close race can't be driven in the GUI; integration test failed before and passes after; full suite 3835 pass

## B-173 · pendingFocusMovesLand polls instead of sleeping 1 s   [done]
Issue: #177
Why: replace the fixed 1 s sleep with an eventually-poll on firstResponder/focusedSurface (moveFocus retries on asyncAfter timers); a disclosed D-178 exception that could flake under a main-thread stall
Accept: replace the fixed 1 s sleep with an eventually-poll on firstResponder/focusedSurface (moveFocus retries on asyncAfter timers); a disclosed D-178 exception that could flake under a main-thread stall
Source: autopilot polish (B-107)
Note: B-204 (2026-10-08) removed the 1 s pendingFocusMovesLand wait from LeoTerminalRowsIntegrationTests; the same sleep remains at LeoContentFocusTests.swift:88,187 — scope this item to those.
Done: 14d7e1c3e b05763dac 2d62ef55f
Verified: not visually verified — test-only change; full suite 3835 pass, mutation check showed the stay-put assertion fails on a late focus steal

## B-174 · Close Terminal undo window is only 5 s by default   [done]
Issue: #178
Why: B-108 verify needed undo-timeout=300s to reach Edit ▸ Undo from the menu; with the default 5 s a human may barely use the restore path — consider a longer Leo default
Accept: B-108 verify needed undo-timeout=300s to reach Edit ▸ Undo from the menu; with the default 5 s a human may barely use the restore path — consider a longer Leo default
Source: autopilot polish (B-108)
Done: 2eae8428a
Verified: not visually verified — the verifier couldn't drive the split/close/undo flow (Return keypress denied by the auto-mode classifier); build, 4 new tests and full suite 3839 pass

## B-054 · Bug — template lists are empty in New Agent and row Set Template   [done]
Issue: #59
Why: with a remote host selected, creating an agent or changing its template shows no templates (principle 3, local = remote; principle 4, everything through Leo)
Accept: with a remote host selected, the New Agent sheet's Template picker lists the remote daemon's templates, not the local CLI's (test with a fake remote fetch); a row's right-click Set Template submenu lists the host's templates on the first open, confirmed by a debug-build screenshot; after a host switch both lists show the new host's templates, never the old host's (test)
Out: no changes to the Agents menu bar ▸ Set Template path (already works); no template editing or creation UI
Note: diagnosis 2026-09-28: (1) SpawnAgentModel.loadTemplates() always calls the local cli.templateList(), ignoring the selected host (the laptop's own leo returns []); LeoAgentActions.templates() already handles remote hosts through LeoTemplateCache plus an ssh exec, verified working from the laptop. (2) LeoAgentRow's Set Template Menu inside .contextMenu fills from row @State through a .task, which likely never runs in the NSMenu-snapshotted context menu (unconfirmed; reproduce first). Suggested fix: one published, host-aware template list on LeoAgentActions, prefetched on host change, read by both.
Source: Evan (/feature, 2026-09-28)
Inbox: 20260929T012753703255Z-9360b771#1
Done: 3a2205a65 (1573 tests, lint clean, review clean). Root causes: SpawnAgentModel used the local CLI regardless of host; the row fetched templates itself after the context menu was built. Verified by screenshot: row Set Template submenu filled on first open (B-054-3), New Agent sheet (B-054-4). The sheet's Template popup and the remote-host path were not visually verified (no AX on the sheet; no autopilot remote host); covered by LeoTemplateListTests with a fake remote.

## B-061 · Tests: inject the template fetch so LeoRuntime tests don't run real ssh   [done]
Issue: #65
Why: since B-054, selecting the remote host "work" in LeoRuntimeConnectionTests also starts a real `/usr/bin/ssh -o BatchMode=yes evan@work … template list` (tests already open real tunnels there). Hang/isolation risk.
Accept: LeoRuntime takes an injectable template-fetch runner; tests pass a fake; no test spawns ssh for templates (assert via the fake).
Out: the existing tunnel tests' real ssh use.
Source: B-054 implementer + review
Done: f859b45c5. LeoRuntime takes an injected template-fetch runner; tests pass a recording fake, so no test spawns ssh for templates Decision D-200.

## B-055 · One content area per window; sidebar selects what's shown   [done]
Issue: #60
Why: principle 6 (the sidebar is the navigation) and principle 1 (Mac-native: Mail/Finder switch content from the sidebar, no tabs)
Accept: no tab bar appears in any window, including after ⌘N or a restored session; clicking a row, Return, or palette choice shows that agent in the window's content area, replacing what was shown; the sidebar (width, collapse, scroll, search) never changes or redraws on a switch (before/after screenshot pair); one agent is on screen in at most one window, and selecting it elsewhere focuses that window (as B-047); tab-only affordances (Attach in New Tab, ⌘-click/⌘↩ new tab, start-tab fill) are removed or remapped, each logged; tests plus screenshots with autopilot-scratch only
Out: the live pool (B-056), plain-shell rows (B-057), splits (B-058); multi-window layouts beyond ⌘N
Source: Evan (/vision revision, 2026-09-28)
Done: 4134ce4f4 6fb5c8c8d (1593 tests, lint clean; general + lifecycle reviews: no blockers). Verified by screenshots: B-055-1 → -2 (start screen → autopilot-scratch in the content area; no tab bar; sidebar geometry unchanged; window titled with the agent; one tmux client), -3 (⌘N window, no tab bar, on-screen row highlighted), -4 (clicking scratch from the new window focused the existing one and closed the untouched start window; still one client).

## B-062 · Rename tab-era internals (AttachTabHost, tabCount, LeoTabTitleSource)   [done]
Issue: #66
Why: after B-055 there are no tabs; internal names still say "tab" (kept to shrink B-055's diff).
Accept: mechanical rename to content/window vocabulary; unify the two "is this an agent" predicates (attachment.isAttach vs leoAgentName, B-056 review) into one source; prune contentVersion on window close; fix LeoLivePoolIntegrationTests' `hiddenSurfaces(in: fixture.origin)` assertions, which check a test-local session id and so pass vacuously; no behaviour change; suite green.
Out: behaviour changes.
Source: B-055 implementer
Done: 93b48c55f, 419cb7a7f, 16e2c07cb, 14a6cfe2c, 99e7b46aa, 465cad581. Tab-era internals renamed to content/attach vocabulary; one agent predicate (isRegisteredAgent primitive, isAgent union); contentVersion pruned on window close; vacuous pool assertions fixed; no behaviour change Decisions D-201..D-205.

## B-056 · Live surface pool: instant switches, detach beyond it   [done]
Issue: #61
Why: principle 6 (switching must feel instant) and principle 2 (calm: no flicker or redraw on switch)
Accept: switching back to one of the N most recently viewed agents shows its existing surface with Ghostty scrollback, scroll position and selection intact, with no new tmux client (test via the attach count); selecting an agent outside the pool evicts the least recently viewed one (its tmux client detaches) and attaches the new one; the tmux client count never exceeds N per window, and none leaks after a close or quit; after an agent restart the shown surface reattaches in place; N is a named constant chosen and logged by autopilot; works the same over the SSH tunnel
Out: persisting pools across app launches; per-agent pinning into the pool
Source: Evan (/vision revision, 2026-09-28)
Done: b9e6ec48a 9d4b8033b b40d3a4bb (1636 tests, lint clean; 1 fix round; re-review: all fixes hold, no CRITICAL/HIGH). Verified live with autopilot-scratch: hide → reveal kept the same tmux client (same tty and created time) and scrollback (B-056-2 → -3, fixed build); cross-window selection released the other window's hidden copy and attached one fresh client (B-056-4, pre-fix build). Eviction past N=4 needs 5 agents: tests only. SSH path: tests only (no autopilot remote host).

## B-063 · Bug — running agents' sidebar order keeps switching   [done]
Issue: #67
Type: bug
Report: The order of the running agents in the sidebar keeps switching around. It's a little jarring.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: Evan (/issue, 2026-09-29)
Inbox: 20260929T161723581510Z-15416219#1
Done: 857387ff9 745f2568e 554584894 1479faac8 (1707 tests, lint clean; general review clean; 0 fix rounds. Root cause: busy agents' last_activity_at leapfrogged on every snapshot; fixed with streak hysteresis (D-118..D-121). Verified by tests (5 of 8 new tests fail on the test-only commit); shots B-063-1..9 show a stable order, but agents were idle so the live leapfrog wasn't exercised)

## B-064 · Bug — no spacing at the top of the sidebar   [done]
Issue: #68
Type: bug
Report: Can we also fix the spacing at the top of the sidebar? It looks like between the title bar of the window, the agents text, and the plus button, there's no space.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: Evan (/issue, 2026-09-29)
Inbox: 20260929T161756385296Z-8ceb2d26#1
Done: 2c56d320f 35f2f475f 4331c902a (1711 tests, lint clean; general review clean; 0 fix rounds. Header now has a 10 pt top inset and ≥8 pt title–button gap via LeoSidebarChromeMetrics (shared with B-065). Verified at native pixels in shot B-064-1: ~14 pt clear below the titlebar, + on the same row. Hidden-titlebar style → B-074)

## B-066 · Bug — ⌘T shortcut collides (agent palette vs quick terminal)   [done]
Issue: #69
Type: bug
Report: I think we have Command-T opening the agent palette but we also have it for the quick terminal so I think we need to update those keyboard shortcuts.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: Evan (/issue, 2026-09-29)
Inbox: 20260929T161943538717Z-c7a22381#1
Done: 930a1f331 (1713 tests). ⌘T was already New Terminal alone after B-057; the remaining clash was the start screen's Choose Agent… tooltip still saying ⌘T. It now reads ⌘O from one constant tied to the menu item by a test. Quick Terminal has no default key (upstream unbound). If ⌘T still opens the quick terminal, check for a toggle_quick_terminal keybind in your personal Ghostty config. Decisions D-125..D-128.

## B-065 · Sidebar convenience button bar (Quick Terminal, New Terminal)   [done]
Issue: #70
Why: One-click access to common window actions from the sidebar, which is the navigation (principle 6), without making a shortcut the only way in; every button also keeps its menu item and shortcut (principle 1).
Accept: a compact bar of SF Symbol icon buttons sits in the sidebar (header or footer, agent's call per HIG) and matches the corrected top-spacing layout; the Quick Terminal button toggles Ghostty's quick terminal (same action as the menu item/shortcut), verified by screenshot of it opening and closing; the New Terminal button creates and selects a plain-shell row exactly as ⌘T does (after B-057); each button has a tooltip naming its shortcut and an accessibility label; tests plus screenshots from the isolated debug build
Out: any other buttons (settings, new agent, search, etc.) — add later as separate items; user-customizable button sets; restyling the rest of the sidebar
Source: Evan (/feature, 2026-09-29)
Inbox: 20260929T161921499761Z-63fc4dc4#1
Done: 2b4c91a31, 84a74db61, 20f63fa80. A sidebar footer bar with New Terminal and Quick Terminal icon buttons; tooltips name the live shortcut; same actions as the menu items Decisions D-206..D-211.

## B-057 · Plain shells as "Terminals" sidebar rows   [done]
Issue: #62
Why: principle 6 (everything on screen comes from a sidebar row) and principle 1 (every action has a shortcut and a menu item)
Accept: a "Terminals" section lists open plain shells, titled by the terminal title; ⌘T (and File ▸ New Terminal) creates a shell and selects it; closing a shell (⌘W, or exit) removes its row and selects a neighbour; shells take part in the live pool like agents; the section hides when empty; tests plus a screenshot
Out: naming or pinning shells; shells on remote hosts beyond what Ghostty already does
Source: Evan (/vision revision, 2026-09-28)

Done: f57f9fefc 54bde45c1 a831d8e4a 8766c056f 53f51762a 518b87ab7 0d22ce11f 3e390d0d0 490cf77c7 0fbb8746e 7d52dd411 773d86267 3aa4bb698 68293ed56 7ea968957 bbb6b2fe5 5d1f1fe3c 78fa2682f 4cc74629c(1700 tests via env-preset runner, lint clean; general + concurrency reviews; implementer-hard, 3 fix rounds). Fixed both prior HIGHs (exit racing a reveal; busy hidden shells now confirm on tab-close/⌘Q). Verified by screenshots B-057-9 (Terminals section, two rows, newest selected), -10 (Close selects neighbour), -11 (section hides when empty). exit, OSC title and pool behaviour: tests only. Follow-ups B-067..B-072.
## B-058 · Splits inside the content area   [idea]
Issue: #63
Why: principle 6 (the layout belongs to the selected row) with splits kept (D-100)
Accept: ⌘D and the editor/file pane still split the content area; a split can show a second agent or shell, picked from the sidebar or palette; every row on screen is highlighted in the sidebar, the focused one distinctly; switching away from a split layout and back restores it intact; tests plus a screenshot of an agent + shell split with both rows highlighted
Out: saved layouts; dragging rows into splits (later polish)
Source: Evan (/vision revision, 2026-09-28)
Note: B-071 verify saw ⌘D / Split Right open the agent palette instead of splitting directly; settle this here.
Question: runner timed out after 3h — build mode, mid fix round: two delta reviews agreed the 4 earlier fixes hold and 1 blocking item remains (the on-screen row reveal only fires once); a verify was in progress. Lane's last commit 36ebe103c. Work kept on autopilot-lane/B-058 (held: shelve refused on untracked build output). Resume it next run?
Answer: punt — not sure we need it; don't resume. Keep the held lane/branch autopilot-lane/B-058 as-is; park the item.
Parked: Evan, 2026-09-30 (D-212). Held lane autopilot-lane/B-058 kept as-is. "/feature B-058" to revive.

## B-175 · Window renders inactive right after Undo New Split   [dropped]
Issue: #179
Why: B-108-5: grey traffic lights after Edit ▸ Undo New Split; possible key-window blip
Accept: B-108-5: grey traffic lights after Edit ▸ Undo New Split; possible key-window blip
Source: autopilot polish (B-108)
Question: couldn't reproduce — 5 Edit ▸ Undo New Split runs and 3 redos on the isolated debug build (menu clicks via Peekaboo) showed no key/main change during undo (NSLog on becomeKey/resignKey/becomeMain/resignMain), coloured traffic lights, and the window key and frontmost; the undo path only moves the first responder. The grey in the B-108 shot was most likely environmental (app not frontmost, or a capture during the agent palette's key handoff). A real-mouse Edit-menu path wasn't tested. Reply "B-175: close" to close it, or "B-175: <exact steps where you saw it>" to retry. Work kept on autopilot-shelved/B-175.
Answer:
Dropped: 2026-11-17 — couldn't reproduce after 5 undos and 3 redos; low-value polish

## B-060 · One sidebar per window, shared by all its tabs   [dropped]
Dropped: superseded before it was built, since tabs are removed (D-098, D-101). Recorded so the queued inbox line is skipped.
Source: Evan (/feature, 2026-09-28)
Inbox: 20260929T012306706070Z-b5d95371#1

## B-001 · Attention model, app side   [done]
Issue: #7
Accept: implement docs/superpowers/specs/2026-09-21-leo-attention-model.md with
D-005 answers (tab focus acks Dock count, row badge stays; focused split =
viewing; ⌃⌥⌘J jump). `LeoAttentionReducer` value type, fixture-driven tests
for every transition. Legacy daemons show Working only. Screenshot row badges
using fixture/scratch data.
Source: roadmap Tier 1
Done: 4e064d6f7 cb18a2a6c 013840a46 465676949 93e0c4f78 60cb67072 f378da52c a0899a492 190b70f4b c5540f3c7 (726 tests). Verified by screenshot with the DEBUG fixture (D-018). Dock badge and notifications were not visually verified.

## B-015 · Attention edge cases before the daemon ships   [done]
Issue: #8
Accept: (a) keep a tombstone incarnation when `retain` drops an agent, so a recreated agent at incarnation 0 isn't suppressed by `lastPosted` (scenario in the final B-001 review); (b) retry a pending /state baseline while the sidebar is hidden (`LeoPollScheduler.swift:125` requires visible), since notifications matter most then; (c) low: a baseline applied outside recovery can falsely bump the incarnation (`LeoAttentionReducer.swift:124`). Each with a failing test first. Must land before the leo daemon ships `attention`.
Source: B-001 final review
Done: c5c24c336 8dfe3aa7c 91fd60791 4fea50a28 a4411496e (866 tests). Also covers leo's 3 live-testing clarifications (unknown never badges; errored survives restart; a fresh row missing the field isn't legacy). Logic only, so not visually verified. Remaining recreate-during-gap edge → B-018.

## B-016 · Tab ↔ row linkage polish   [done]
Issue: #9
Accept: (a) medium, plausible: when clicking a row in a non-key window, the window's activation focus report can land after the tap (it's async via AsyncStream + Task, `LeoAttachCoordinator.swift:74`) and snap the selection back; make the click win deterministically; (b) the row's hover "Attach" button draws over the agent name (shot B-006-3.png); (c) low: `GhosttyAttachTabHost.focusedHandle` uses the controller's focusedSurface, not the first responder, so clicking back into the same terminal after selecting another row doesn't reselect; (d) low: app reactivation sends nil then the real focus, which overwrites an arrow-key selection.
Source: B-006 reviews + visual check
Done: c25cf3523 82c835016 ab3f8c6ff 7d2b676e7 89ff485c9 79f8d61f2 7a3728f4f (867 tests). Verified: shot B-016-1.png (hovered long name truncates before Attach). (a), (c) and (d) are covered by tests only. Test gaps from the review → B-019.

## B-019 · Tests for the host focus sequence and the ordered relay   [done]
Issue: #10
Accept: (a) a host test that collects `lifecycleEvents` around `makeFirstResponder` and checks the exact order: viewing is reported before focus, and focusing the sidebar yields only `.focusChanged(nil)` (`GhosttyAttachTabHostFocusTests.swift:10`); (b) a test that fails if `focusedAgentChanged` stops going through `LeoOrderedRelay` (`LeoRuntime+Attention.swift:10`).
Source: B-016 second review
Done: c92565ac3 ad537d10e 79d5d9375 6be661a48 24000299e (1132 tests). Each test was proven by breaking what it guards (swapped yield order, viewing = focusedHandle, relay bypassed with a Task, a spurious report one hop late). Test-only, so no screenshot. 3 fix rounds; the final HIGH → B-028 (D-045).

## B-028 · Focus test: require the catch-up before asserting   [done]
Issue: #11
Accept: `reports` in `GhosttyAttachTabHostFocusTests.swift:168` ignores a false `caughtUp()`, so an extra yielded report that never reaches the recorder can time out while the order check still passes. Fail the step when `caughtUp()` is false; prove it by dropping one report in the recorder.
Source: B-019 fourth review (D-045)
Done: 256eeec38 1f924ee53 (1132 tests). Each step shares one 20 s deadline and fails at its call site when a report is lost (proven by dropping one in the final step and one mid-sequence). Test-only, so no screenshot. Re-review: MED (drainMainQueue has no deadline) and LOW (a late arrival passes) dismissed: only a main thread stalled for 40 s+ triggers the MED, and the test still fails then.

## B-017 · File-access polish   [done]
Issue: #12
Accept: (a) fix the doc comment in `LeoHostConfiguration.swift:67-71` to say the hash covers the app's argv inputs, not ssh_config aliases; (b) home dirs longer than ~33 chars exceed the control-path budget and lose file access; consider a shorter token or a private short dir; (c) remote errors are vaguer than local ("Failure"); map SFTP status codes more finely where possible.
Source: B-003 reviews
Done: 97781e299 f8b3b4350 fb1bb244b 119697892 198da68e3 adb143d49 1c8ae5131 2f5f51b4d abf708a54 (908 tests). Control sockets now live in the per-user cache dir, a fixed 86 bytes whatever the home dir length; foreign-owned sockets are refused; a vanished socket gets a "Reconnect" message; SFTP errors are specific, and server text and filenames are sanitized. No UI, so no screenshot. Remaining sanitizer gaps → B-020; daemon-socket length → B-021.

## B-020 · Sanitize every error string at one choke point   [done]
Issue: #13
Accept: sanitize `reason`/`detail` once, where it renders (`LeoFileAccessError.errorDescription`), instead of at each source. This closes paths from B-003 that are still raw: the SFTP rename temp name `kept` (`LeoSFTPFileBackend.swift:120`), Foundation's `localizedDescription`, which embeds raw local filenames (`LeoLocalFileBackend.swift:145`, `LeoFileAccessError.swift:44`), and the transport's `describe(error)` (`LeoSFTPTransport.swift:124`). Also: add the missing double-quote lookalikes (U+2E42, U+1F676–1F678, U+05F4, U+02BA, U+3003, U+02DD); wrap interpolated names in FSI…PDI so RTL names can't reorder the surrounding text; raise the mark cap to 3–4 for Hebrew and Indic text; keep tag characters after U+1F3F4 (subdivision flags). Test first, with a spoofing filename through every backend.
Source: B-017 third security review (D-032)
Done: ad0807785 796b0a2ec 8b6494d45 935b5a600 (1122 tests). Errors are sanitized once where they render; untrusted parts are wrapped in FSI…PDI; invisible characters survive only from an allowlist (D-042). Error text only, so not visually verified. 3 fix rounds; the last review's HIGH → B-026 (D-043).

## B-026 · Presentation selectors only after emoji   [done]
Issue: #14
Accept: (a) HIGH: FE0E/FE0F survive after any visible character (`LeoTextCleaner.swift:97-99,128-132`), so a filename can carry ~1.58 hidden bits per character. Keep them only right after a pictographic base (the same check the ZWJ rule uses). The property test (`randomInvisiblesLeaveAtMostOneZeroWidthScalarPerVisibleCharacter`) passes either way; add a test that a selector after a letter is dropped. (b) NIT: ZWNJ checks only the next scalar is a letter (`:104-105`); check the previous one too. (c) The SFTP security review role (codex/gpt-6-sol) failed with "Model metadata not found" all run; B-020 was reviewed by the Sonnet fallback.
Source: B-020 final review (D-043)
Done: e5efc61b4 ac9539839 5a44072dd 03ac88d26 (1136 tests). Every surviving invisible now changes what's drawn and the output is NFC (D-046, D-047), using Unicode 18 tables. (c): review.security routed fine today. Error text only, so no screenshot. 3 fix rounds; the 4th review was clean. The dismissed LOW → B-029.

## B-029 · Cleaner: prefix trie for ZWJ matching; ICU-version drift   [done]
Issue: #15
Accept: (a) longest-match ZWJ tries every RGI sequence that starts with the first scalar (356 for 👩); a run of ~1,600 👩 costs ~570k candidate checks, bounded only by the scan limit. Use a prefix trie, with a timing test on a worst-case run. (b) The Unicode 18 base lists sit next to `isEmojiPresentation`, which comes from the OS's ICU; add a test that every embedded variation base has a defined presentation under the running ICU, so drift shows up.
Source: B-026 third review (LOW)
Done: 0747da6d4 cef6e152a (1249 tests). 👩×1,600: 574,400 → ~3,200 steps. Differential over 35,546 inputs: 0 differences. All 371 variation bases are emoji under this machine's ICU (D-066). review.security clean. No UI change, so no screenshot.

## B-021 · Forwarded daemon socket path budget   [done]
Issue: #16
Accept: the forwarded daemon socket in `~/.leo/state/leoterm/` has a 100-byte limit, so home directories longer than roughly 38–58 characters (depending on host name) break the whole tunnel. Move it to the same private per-user cache dir as the control sockets (`LeoControlSocketDirectory`), with the same checks. Failing test first with a long fake home.
Source: B-017 implementer report
Done: cda6610e8 (1130 tests; 8 new in LeoTunnelSocketPathTests, which failed first). No UI and no remote host, so not visually verified. Review: one MEDIUM, dismissed (D-044) → B-027.

## B-027 · One tunnel per host, enforced   [done]
Issue: #17
Accept: (a) `LeoTunnel.removeStaleSocket` (`LeoTunnel.swift:186-190`) unlinks whatever is at the bind path. It's safe today only because `LeoRuntime` shares one `LeoHostSelection`; `LeoAgentActions` can still build its own (`hostSelection ?? LeoHostSelection(...)`). Make a second live tunnel for the same host impossible by construction (remove the fallback or route through one owner), and have the unlink go through `LeoControlSocket` so it can tell an orphaned forward from a live sibling. (b) Tunnel records saved before B-021 point at the old path; add a test for the launch-time cleanup. (c) `LeoSocketActivityClient` (`:57-89`) retries the event stream on an exponential backoff. That's an auto-reconnect timer, against principle 5; fold it into B-007's manual Retry.
Source: B-021 review + implementer report
Plan (D-051): single-instance per bundle at launch; then (a) = remove the `LeoAgentActions` fallback, (b) = the launch-cleanup test, (c) stays in B-007.
Question: architecture may be wrong. After 3 fix rounds (77957fcdf probe → 9bdf7cb22 flock per path (D-049) → 07e8aaa59 → 93032ed6e per-path records + confirmed reaping), every review still found new HIGHs, all about two copies of the same bundle racing over shared tunnel state: an ssh started before its record is written, a record cleared after the lock is released, and (new) a kept lock that Retry can never recover. Reverted in 75f5b8eda; the code is as before B-027. I'd pick making Leo single-instance per bundle (an app-level lock at launch; a second copy activates the first and quits). Then only crash orphans remain, which the old reap already handles, and (a) shrinks to removing the `LeoAgentActions` fallback plus the (b) test. That removes running two copies of the same build side by side (`open -n`), so it's your call.
Answer: yes — make Leo single-instance per bundle (a second copy activates the first and quits), as recommended.
Done: 10be4b608 6fec65c82 67de1e864 682f967c4 73109b6c3 (1163 tests). Leo is single-instance per bundle ID (D-051); an unsafe lock path fails closed with an alert (D-053); `LeoAgentActions` takes the runtime's one `LeoHostSelection`; legacy records are cleared, never signalled. Verified: shots B-027-1 (a second `open -n` exits, the first stays frontmost) and B-027-2 (the "Leo can't start" alert for a symlinked lock). 1 fix round; re-review clean. Note: 10be4b608 and 6fec65c82 also carry a 1 MB `macos/default.profraw`, untracked again in 682f967c4 (history not rewritten).

## B-032 · Tests leak tunnel sockets into the real cache dir   [done]
Issue: #18
Accept: the per-user cache dir (`$(getconf DARWIN_USER_CACHE_DIR)leo`) held ~70 stale `lt-a14bb2a8-*.sock` files (plus a few `.sock.lock`) timestamped through today's test runs. Find the tests that create them, point them at a temp dir (inject the directory), and add a check that a full run leaves the real dir unchanged. Don't delete the existing files; list them in the report.
Source: B-027 visual check
Done: f6a591e0a 41a653cfd aeb23c6b5 b03191132 (1244 tests). Root cause: `LeoRuntimeConnectionTests.failureDuringGatedFlavorDetection…` built a LeoRuntime on the real socket dir and SIGKILLed the fake ssh; six more test sites used real dirs. The `.sock.lock` files came from the reverted B-027 attempt. A bundle guard now fails the run if the real dirs gain entries (D-064). Existing files left in place: 116 `lt-a14bb2a8-*.sock`, 5 `*.sock.lock`, 1 instance lock (2026-09-23 11:38–21:54), plus the old `/tmp/leoterm-tests-hosts`. Test-only, so no screenshot. 2 fix rounds.

## B-033 · "Leo can't start" alert: readable path   [done]
Issue: #19
Accept: the alert prints the full `/var/folders/…/C/leo/…instance.lock` path, which wraps mid-word (shot B-027-2). Abbreviate it (e.g. `…/leo/<file>`) and add a "Show in Finder" button next to Quit.
Source: B-027 visual check
Done: 7dd3ea2bf f93fab899 e2736fec7 (1269 tests). The sentence is path-free; `…/leo/<file>` sits on one middle-truncated line with the full path as tooltip; Show in Finder reveals the lock (or its folder if it's gone) and keeps the alert up (D-069, D-070). Verified: shots B-033-1 (first build, mid-word break) and B-033-2 (fixed). Show in Finder not clicked live: the alert's AX tree is unreachable (same as B-035); unit-tested through an injected reveal. 2 fix rounds.

## B-034 · DEBUG hook to open a file in the editor at launch   [done]
Issue: #20
Accept: GUI checks of the editor can't get past the Open File panel (Peekaboo: axElementNotFound / focusVerificationTimeout; osascript keystrokes not allowed). Add a DEBUG-only `LEO_OPEN_FILE=<absolute path>` env that opens that local file in the editor pane of the first window once it's up, like Open File in Editor. It must compile out of release builds, with a test. Then screenshot B-024's `Closing “…”…` banner (launch with `LEO_SLOW_SAVE_SECONDS=30`, edit, ⌘S, ⌘W).
Source: B-030 visual check
Done: 2c05c0b83 de2c47114 (1177 tests). Verified: shot B-034-1 (`LEO_OPEN_FILE` opens demo.swift in the first window's editor pane). The banner shot is still missing → B-035. 1 fix round; re-review found only a LOW (dismissed, D-056).

## B-035 · Screenshot the editor's "Closing…" banner   [done]
Issue: #21
Accept: capture B-024's `Closing “…”…` banner (debug app with `LEO_OPEN_FILE` + `LEO_SLOW_SAVE_SECONDS=30`). Typing into the editor works with `peekaboo type --foreground --window-id`, but after ⌘W the "Save changes?" alert can't be reached (axElementNotFound for its window, also via `peekaboo dialog`), and `peekaboo press cmd+s` didn't seem to save. Try File ▸ Save via `peekaboo menu click`, then File ▸ Close while the save runs. If alerts stay unreachable, say what would unblock it.
Source: B-034 visual check
Done: verification only, no code. Shots B-035-2 (the "Do you want to save…" alert, captured by its window id), B-035-4 (`⌛ Closing “b035.txt”…` while a 30 s held save runs), B-035-5 (pane gone once the save landed; file on disk has the edit). Unblocked by a global `peekaboo press return --foreground` after checking the debug app is frontmost (the alert has no AX element). Recipe in verify.md. Polish → B-045.

## B-018 · Drop the recreate heuristic: dedupe on (boot, name, revision)   [done]
Issue: #22
Accept: leo confirmed (2026-09-22, spec addition) that a revision is monotonic per agent NAME per boot, including across delete and recreate; revisions only go backwards when boot_id changes. So remove the backwards-revision heuristic from `LeoAttentionReducer` (incarnation bumps on retain/recovery, tombstones and their 64-cap, `droppedFloors`) and key notification dedupe on (bootID, name, revision). A revision ≤ the last seen for that name in the same boot is a duplicate; a recreated agent simply continues at higher revisions. Keep: list-driven deletion of display state, reset on boot change or host switch, and everything from B-015's (b), (d), (e), (f). Rewrite or delete the heuristic's tests; add fixture tests for the three gaps from B-015's third review (a recreated agent's first signal buffered during recovery notifies; an agent re-added by a baseline at the same revision keeps its Dock acknowledgement; a first seen revision equal to the old floor is a duplicate by contract).
Source: B-015 third review + leo reply (D-027)
Done: f2ed8537a (858 tests; 12 heuristic tests removed, 4 contract tests added; 126 fewer lines). Review clean; 3 LOWs dismissed (D-028). Logic only, so not visually verified.

## B-002 · Request daemon `attention` field from the leo agent   [done]
Issue: #23
Accept: send the leo agent the exact contract from the spec's "Leo-daemon
prerequisite" section; log the reply/ETA in DECISIONS.md. No leo repo edits.
Source: attention spec; D-006
Done: contract sent 2026-09-22 (D-010); leo accepted in principle, ETA pending Evan's approval of the daemon spec (D-011).

## B-003 · File access layer (local FS + SFTP)   [done]
Issue: #24
Accept: one `LeoFileAccess` protocol, local backend and SFTP backend over the
existing SSH ControlMaster for the selected host; list dir, read, write
(atomic), stat/mtime conflict check. Tests with a local sshd or fake.
Source: Evan, vision session; D-003, D-007
Done: 7fd10dad9 6f92f70e9 9b466088a a0b838dcd 1c7c93e5f 7858fbda8 4ee7c8353 515e6554b e780ead10 6f52a67c8 da7fca9c4 (839 tests; the shared contract suite runs against local, sftp-server over pipes, chunked, and no-posix-rename). No UI, so no screenshot. The opt-in E2E against localhost reached the real ControlMaster, but SFTP is disabled in this Mac's sshd_config.

## B-004 · Editor pane for surfaced files   [done]
Issue: #25
Accept: ⌘-click a path / OSC 8 link in an agent's terminal opens it in a Leo
editor pane (syntax highlight, edit, ⌘S save, external-change detection).
Relative paths resolve against the agent's workspace. Works local and remote.
Source: Evan, vision session; D-007
Done: 5980d43a6 95eff7499 8516b9867 f25eefc0c 60b6c5f72 e47c78546 f401ac93e cfb66debf 5036f153b 9db8771af a820ef868 53a8e62b8 120129672 90e96b9ea 0b6569257 eca4cfbc1 a0f19db31 5cd057694 676f70548 (1027 tests; the app launches and stays up). Verified: shot B-004-1.png (Open File in Editor shows a highlighted Swift file in a trailing split). ⌘-click was covered by tests only; with only real agents available, clicking into an agent terminal is off limits. Remote was tested against sftp-server over pipes, with no live remote. Leftovers → B-022 (D-034).

## B-022 · Editor pane: close-gate edge, split width, wiring tests   [done]
Issue: #26
Accept: (a) MEDIUM: the close gate asks only about editors that were dirty when the close began (`LeoUnsavedEditorsGate.swift:97,122`). An editor edited while a system-quit "Keep Waiting / Quit Anyway" offer is up is never asked. Pass the close's full entries into `Resolution` and re-check `hasUnsavedEdits`, with a test. (b) MEDIUM, plausible: logout with a hung SFTP save relies on a second ⌘Q reaching the delegate while `.terminateLater` is pending; check that on the laptop, or offer leave-anyway from within the pending system quit. (c) The pane opens at its 320 pt minimum, not 50/50; position it after the un-collapse finishes, the way the sidebar restores its width. (d) Tests for the TerminalController wiring: `leoKeepForUnsavedEdits`, the early returns in `closeTabImmediately` and `closeWindowImmediately`, the ⌘W override. (e) LOW: the quit review says "Close Anyway" instead of "Quit Anyway"; the offer sheet queues behind an existing sheet.
Source: B-004 reviews
Done: 59ffb1fbd 4130f9e75 e43aaa796 7a5ef7310 a89b18a3c 363468b41 98a558bdf e89dc3ff6 445437a58 af5762504 9865e60b3 b9dd6e318 eeb6b86b2 bbcf58601 (1095 tests). Verified: shot B-022-1 (at 1400 pt the editor opens at half the width it shares with the terminal). The hung-save banner needs a hung remote save to appear, so it's covered by tests only. 3 fix rounds; the 4th review found only LOWs → B-024.

## B-024 · Editor close-wait polish   [done]
Issue: #27
Accept: (a) the editor goes read-only whenever the model queue is busy (`LeoEditorPaneModel.swift:85`), even before the unsaved-changes prompt shows (e.g. a close queued behind a slow Recent open); lock only after the prompt is answered. (b) A plain ⌘W close (no quit) waiting behind a hung remote save locks the text with no explanation; show a small "Closing…" notice whenever `isWaitingToClose`. (c) The new gate test's 50 ms negative check would also pass if the wait gave up early; make it assert on an event instead.
Source: B-022 fourth review
Done: 810596a0a 188851f1f 6a6be8646 7d10d709e 605d43e68 (1145 tests). The text locks only once a close is committed (per-close tokens; the model refuses edits synchronously); `Closing “<file>”…` banner; the gate test waits on an event; DEBUG `LEO_SLOW_SAVE_SECONDS=<n>` delays saves so the banner can be seen. Not visually verified: auto mode refused peekaboo type/press/click, so the Open File dialog couldn't be submitted. 2 fix rounds; the 3rd review found only a LOW → B-030.

## B-030 · Editor: keep the selection when a racing keystroke is refused   [done]
Issue: #28
Accept: a keystroke that races the close lock reloads with `keepingSelection: true`, but `LeoEditorTextView.swift:74` collapses the selection to a caret; if the save then fails and the pane unlocks, the selection is gone. Keep the full range, with a test. Also screenshot B-024's `Closing “…”…` banner (launch with `LEO_SLOW_SAVE_SECONDS=30`) once GUI input is allowed again.
Source: B-024 third review
Done: 31a72e027 0fd885414 ca7f95730 (1171 tests). A refused keystroke restores the whole selection, snapped to whole characters; reloads keep a caret (D-055). Not visually verified: Peekaboo can't focus the Open File panel and osascript may not send keystrokes, so no file could be opened; the banner shot moves to B-034. 2 fix rounds (the first implementer window was lost; a fresh one did round 2); 3rd review clean.

## B-025 · Timing-sensitive test flakes under load   [done]
Issue: #29
Accept: `LeoSidebarFeedActivityCoalescingTests` failed once and `LeoSyntaxHighlighterAdversarialTests` hit its time limits several times and `LeoProcessRunnerTests/timeoutEscalatesToSIGKILL` took 3.9 s against 3 s, all while the machine's load average was ~100 (2026-09-23, B-022/B-020 runs); all passed on rerun. Make both deterministic (inject a clock, or measure work instead of wall time) and prove 10/10 under load.
Source: B-022 implementer runs
Done: cbc79e25c ba6e9d140 e37de61ee 1f96bee20 4eb3f5fa5 6e1267756 ba23155a9 (1146 tests). SIGKILL escalation driven by an injected `LeoProcessScheduler` (+ a `.dispatch` test); the highlighter counts ICU match steps instead of timing (budget 1 tick/128 chars); the coalescing tests use an event-driven fake clock. Each passed 10/10 under 28× `yes` load and each was proven by breaking what it guards. Test-only, so no screenshot. 3 fix rounds; the final MED (pid reused by another child in the failure-only cleanup) dismissed.

## B-031 · Flake: LeoSidebarFeedFixTests/sseRefreshTask…   [done]
Issue: #30
Accept: `sseRefreshTaskReplacesAPendingPredecessorAndIsCancelledOnStop` failed once at load ~245 (`clock.sleepCount == 1`). Its test clock removes cancelled sleeps asynchronously, the pattern B-025 replaced in the coalescing tests; apply the same fix and prove 10/10 under load.
Source: B-025 implementer run
Also seen (B-034, 2026-09-23): one full run stopped after 828 of 1177 tests with no summary and no crash marker; the rerun passed. Find out why.
Done: 05ec8fd2d 3e3859708 235748c7a b32c98cd4 40fdb2b8a (1180 tests). The SSE test uses the shared firing clock and checks exact pending sleeps (10/10 under 28× `yes`; proven by removing each cancel). The 828-test stop was the script's 400 s timeout on a heavily loaded machine; the script now fails loudly (D-057). Also fixed: parallel `xcodebuild test` hosts were quit by the single-instance check. Test-only and launch-time logic, so no screenshot. 2 fix rounds; 3rd review clean. Other load flakes → B-036.

## B-036 · More sidebar-feed flakes under load   [done]
Issue: #31
Also seen once (B-032 run): `LeoSidebarFeedDisconnectTests/aPassingWakeCheckChangesNothingAndIsNotRepeated`.
Accept: under 4× load (B-031 run) `LeoSidebarFeedRecoveryTests` failed 19 times (~4 s each), `LeoSidebarFeedAttentionRaceTests` 4, `LeoSidebarFeedHostSwitchTests` and `LeoSidebarTests` once each. Find each root cause, move them onto `LeoFiringClock` or event-driven waits, prove 10/10 under load and that each still fails when its behavior is broken.
Source: B-031 implementer run
Done: 744ff0a71 fa3a8ff43 c4498f88e d32b2f060 0a9f77d2f b301bc587 (1244 tests). All 13 LeoSidebar* suites 10/10 under 42× load (2020/2020); each flaky test failed when its behavior was broken. Causes: wall-clock deadlines, a Disconnect count taken before the post-baseline emission, an AttentionRace restart wait satisfied too early, and a defaults domain shared across parallel hosts. No product race (D-065). Test-only. The first implementer hung in a hook and was replaced. Follow-ups → B-039, B-040.

## B-039 · Tests leave empty preference plists behind   [done]
Issue: #32
Accept: `~/Library/Preferences` holds ~830 empty stubs from test runs (737 `LeoSidebarFeedRecoveryTests.picker.<UUID>`, 45 `…visible.<UUID>`, 44 `LeoSidebarTests.widths.<UUID>`, plus fixed-name ones); `removePersistentDomain` doesn't remove the file. Inject an in-memory defaults store (or a single reused suite per test class, cleared per test) so a full run adds no plist files, and add that to the B-032 bundle guard. Don't delete the existing stubs; list them.
Source: B-036 review
Done: 558a0585e a00d37484 b9cc40d4b (1360 tests). Tests use an in-memory `UserDefaults` subclass; the bundle guard fails on any new `Leo*Tests*`/`Ghostty*Tests*` plist (D-080). Full run: 0 new plists (was +74). Break-checked (a real suite back in `LeoSidebarTests.widths` → guard fails). 1 fix round; 1 LOW dismissed. Test-only. Stubs → B-044.

## B-044 · Delete the old test preference stubs   [done]
Issue: #33
Accept: ~/Library/Preferences on Dionysus holds 31,098 empty stubs from old test runs (list: /private/tmp/b039-stubs.txt; mostly `Leo*Tests.<UUID>.plist` and 4,220 bare `<UUID>.plist`). B-039 stopped new ones.
Question: Needs Evan to do: deleting user files is on the Never list. OK to move the `Leo*Tests*` ones (not the bare UUIDs, which may not all be ours) to the Trash? I'd pick yes; the bare UUIDs stay.
Answer: accept your recommendation (yes; the bare UUIDs stay)
Needs Evan to do: moving files to the Trash is still on the Never list (an answer settles the call, not the action). Run on Dionysus: `mkdir -p ~/.Trash/leo-test-stubs && find ~/Library/Preferences -maxdepth 1 -name 'Leo*Tests*.plist' -exec mv {} ~/.Trash/leo-test-stubs/ +`, then mark this done.
Done: by Evan 2026-09-24: 26,878 `Leo*Tests*.plist` moved to ~/.Trash/leo-test-stubs; bare UUID plists untouched (D-089). No commits.

## B-040 · AttentionRace: `…RecoveryListIsStillInFlight` doesn't guard boot reset   [done]
Issue: #34
Accept: the test still passes with boot reset disabled, because no fetch returns the old boot's data; it fails only when the recovery baseline is skipped. Redesign it so an old-boot answer arrives in flight and the test fails when boot reset is broken.
Source: B-036 implementer break-check
Done: 669c92d1f 892b6f18e fb92b79d9 (1352 tests). Test-only: an old boot's buffered needs_input now outranks the new baseline unless boot reset works (D-079). Break-checked (boot reset off, post-restart baseline skipped: both fail); 10/10 under 3× core-count load. 2 fix rounds (review.concurrency: list deadline race, fetch-count ambiguity); 1 LOW dismissed. Not visually verified (test-only).

## B-005 · Per-agent workspace browser   [done]
Issue: #35
Accept: from a sidebar row (context menu + shortcut), browse the agent's
workspace tree via B-003 and open files in B-004's pane. Keyboard navigable.
Source: Evan, vision session; D-007
Done: 864a16bc6 7204dd557 a2620137c 75a0feeef 860df8083 (1069 tests). Verified: shots B-005-1..5 on autopilot-scratch (row menu ▸ Browse Files, arrow and →/← navigation, Return opens a highlighted file, ⇧⌘. shows dotfiles; in an 800 pt window the sidebar collapses so the terminal keeps its room). Remote tested with the SFTP fake only. Polish → B-023.

## B-023 · Workspace browser polish   [done]
Issue: #36
Accept: (a) hidden files show dimmed when Show Hidden Files is on, like Finder; (b) opening a new root waits for the old SFTP access to finish closing before its first listing (`LeoWorkspaceBrowserModel.swift:153`); start the listing first; (c) the 300 pt terminal floor is only enforced when a pane opens, not when the window narrows or ⌘⇧L shows the sidebar again. Decide whether that matters in use.
Source: B-005 visual check + second review
Done: 30233456a aa5f8d878 39441c27d 36aee4e9e fac40cd67 b6a773954 f8c0c7c77 abd49da71 459098e6b (1207 tests). Hidden entries dim; a new root lists at once and the old access closes immediately and for good; the terminal keeps 300 pt on resize and ⌘⇧L is greyed out when the sidebar can't fit (D-058, D-059, D-060). Verified: shots B-023-1 (at 700 pt the terminal holds 300, the editor gives way) and B-023-2 (back at 1400 the editor regains its width). (a) and (b) are covered by tests only (no autopilot-scratch agent to browse). 2 fix rounds; the 3rd review's two P2s dismissed (D-060). Sidebar return on a single jump → B-037.

## B-037 · Floor-collapsed sidebar doesn't return on a single big widen   [done]
Issue: #37
Accept: with the editor open, resizing 1400 → 700 → 1400 in single jumps brings the editor back but not the sidebar (shot B-023-2); in the round-1 build it did come back. D-059 says a floor-collapsed sidebar returns once the terminal keeps 300 + 24 pt. Add the single-jump case to the real-window harness and fix.
Source: B-023 visual check
Done: 9307c661c (1239 tests). Two causes: a divider move after regrowth never re-checked the sidebar, and the editor's width was recorded after NSSplitView had already shrunk it (D-063). Verified: shots B-037-1/2/3 (1400 → 700 → 1400 in single jumps: the sidebar and the editor's full width both return). Review clean.

## B-006 · Tab ↔ row linkage   [done]
Issue: #38
Accept: highlighted row follows the focused attach tab; tab-count glyph on rows
with live tabs; clicking a highlighted row focuses its tab.
Source: roadmap Tier 2
Done: 54ae397a2 e05e818b7 71d366ad1 e07fa6b65 (744 tests). Verified with shots B-006-1..4 using autopilot-scratch.

## B-007 · Disconnected state   [done]
Issue: #39
Accept: on tunnel drop or wake, grey the list and show a Retry banner instead
of stale rows. Manual retry only. Includes B-027(c): replace `LeoSocketActivityClient`'s exponential-backoff stream retry with this Retry (D-048).
Source: roadmap Tier 2
Done: 7a2bf5da5 4f1cd16b7 0ed8a6b8f (1237 tests). A dropped stream, a dead tunnel or a failed wake check dims the rows and shows "Disconnected from <host>" with Retry (Agents ▸ Reconnect, ⇧⌘R); the backoff is gone (D-061, D-062). Verified: shots B-007-1 (banner over dimmed rows) and B-007-2 (Reconnect restores rows and badges), on the first build; the 2 fix rounds changed phase ordering and error sanitizing only. Banner polish → B-038.

## B-038 · Disconnected banner: reason text wraps mid-word   [done]
Issue: #40
Accept: in the default-width sidebar the banner's reason breaks mid-identifier (shot B-007-1: "LEO_-FORCE_DISCO…"), and the main pane's "Choose Agent…" stays enabled while disconnected. Truncate the reason to one line with the full text in a tooltip, and disable or explain Choose Agent while disconnected.
Source: B-007 visual check
Done: 622783dad d1e8e149a (1254 tests). The reason is one line with the full text as a tooltip; Choose Agent… is disabled (plain bordered) with "Disconnected from <host>. Reconnect first (⇧⌘R)." (D-067, D-068). Verified: shots B-038-1 (one-line reason), B-038-2 (visibly disabled button). 1 fix round. New: B-041.

## B-041 · Palette's disconnected row: same one-line treatment   [done]
Issue: #41
Accept: the command palette's disconnected row shows the same banner text as the sidebar but wasn't given B-038's one-line truncation + tooltip. Match it.
Source: B-038 implementer
Done: 40966ae59 (1347 tests). The palette row reuses the sidebar's banner value: one-line reason, tooltip, accessibility label (D-077). Verified: shot B-041-2 (palette row, `LEO_FORCE_DISCONNECTED=1`, New Tab); the forced reason is short, so the "…" isn't visible. Review: 1 LOW dismissed.

## B-008 · Fix order-dependent test flake + swiftlint baseline   [done]
Issue: #42
Accept: `LeoHostSelectionReloadTests.editingAnUnrelatedHostDoesNotReselect`
passes 10/10 in full serial runs (pid-file read race in
`LeoHostSelectionTestSupport`); clear the 3 `large_tuple` violations in
`macos/Tests/Leo/LeoAttachCoordinatorTests.swift:316-319`.
Source: roadmap Test infra; vision-session test run
Done: d806f8ecf c3edaf507 a80bd0475. Root cause: fake_ssh wrote the pid file non-atomically. 10/10 full runs; swiftlint clean. Also fixed the Observe 50 ms deadline flake. Test-only change, so no screenshot.

## B-009 · Search polish   [done]
Issue: #43
Accept: ⌘F focuses the sidebar filter, fuzzy match, Escape clears.
Source: roadmap Tier 2
Done: 93a8c5b9f 823a717fb 03974e177 (1309 tests). Agents ▸ Find Agent… (⌥⌘F, since ⌘F is Ghostty's Find) shows and focuses the filter; ranked fuzzy match with bold matched letters; Escape clears, then returns focus; Return = click the top row (D-071, D-072). Verified: shots B-009-1 ("lha" → leo-home-assistant), B-009-2 (Escape clears), B-009-3 (hidden sidebar → shown + focused, bold "vit"). 1 fix round. New: B-042.

## B-042 · Agent palette: use the sidebar's fuzzy matcher   [done]
Issue: #44
Accept: the agent palette (Choose Agent… / ⌘T picker) still uses substring filtering. Reuse `LeoFuzzyMatcher` ranking and bolding so both searches behave the same.
Source: B-009 implementer
Done: 9a355633e (1352 tests). Palette ranks and bolds with `LeoFuzzyMatcher`; secondary field is repo (D-078). Verified: shot B-042-1 ("lha" → leo-home-assistant on top, bold letters). Review clean.

## B-010 · Sort and pin   [done]
Issue: #45
Accept: default sort by last activity; pin favourites to top; remember
collapsed sections.
Source: roadmap Tier 2
Question: architecture may be wrong — the pin, collapse, Name sort and menus all worked (shots B-010-2..5), but advancing Last Activity from live `agent_activity` events keyed only by agent NAME failed review 4 times running: a stale /observe/state fetch or SSE recovery can put a deleted agent's activity on a recreated namesake, or drop a just-spawned agent's activity (commits c7e629b18..94cb3a42b, reverted in f6dfc8aec). I'd pick re-scoping it: sort by `last_activity_at` from /observe/state snapshots only (no event-driven reordering, which is also calmer), and ship pins/collapse/Name sort as they were. The alternative is asking the leo agent for a per-agent incarnation id on list/state/events so activity can be keyed by (name, incarnation). OK to re-scope?
Answer: accept your recommendation (re-scoping it: sort by `last_activity_at` from /observe/state snapshots only (no event-driven reordering, which is also calmer), and ship pins/collapse/Name sort as they were)
Done: dfe6f29e8 (1393 tests). Snapshot-only Last Activity sort (D-082, D-085); pins (⌥⌘P, row menu), collapsible sections per host, Sort By ▸ Last Activity / Name restored from the reverted attempt minus event-driven activity. Verified: shots B-010-1 (Pinned + activity order) and B-010-2 (Name sort). Review clean.

## B-011 · Row metadata   [done]
Issue: #46
Accept: relative "last active" time and current task line; tokens/cost only
when the daemon exposes them.
Source: roadmap Tier 2
Done: a8b800d41 fd679d90a 8b5808341 (1338 tests). Rows show "· 13h" / "· Sep 23" from identity-checked /observe/state snapshots (`started_at` match), and a task line when the daemon reports `current_action` (none live today). Tokens/cost aren't exposed per agent, so they're omitted (D-074, D-075). Verified: shots B-011-1 (first build, time truncated) and B-011-2 (time always shown). Task line not seen live (no agent reports one); unit-tested. 2 fix rounds. New: B-043.

## B-043 · Row subtitle squeezes the template to "clau…"   [done]
Issue: #47
Accept: at default sidebar width, B-011's never-truncating time squeezes the template to "clau…" or "…" (shot B-011-2). Drop the template from the subtitle when it can't fit at least ~5 characters, or move the time to the trailing badge column, so the line reads cleanly.
Source: B-011 visual check
Done: bb7b9f81c 94685a65c (1346 tests). The template drops when fewer than 5 chars would show; a template that fits whole always shows (D-076). Verified: shot B-043-1 ("claude · Finished · 16h", "assist… · Finished · 16h"). 1 fix round (review MED: whole-fit check first); re-review clean.

## B-045 · Editor "Closing…" banner replaces the header with a near-empty strip   [done]
Issue: #48
Accept: while a close waits on a save (shot B-035-4), the pane's header row (file name, path, mode) disappears and the banner sits alone at the right edge of an otherwise blank strip. Keep the header visible and show the banner as its own leading-aligned row (or in the header's trailing status slot), matching the other editor banners.
Source: B-035 visual check
Done: 10ec5d41f 350a88ecc f778624b5 (1395 tests). Two causes: the pane's stack didn't stretch rows (banner hugged the right edge), and `LeoEditorBannerView.draw` filled the whole dirtyRect, which macOS 14+ lets reach past its bounds, painting over the header and separator. Rows pinned to the pane width; the fill clipped to bounds (D-090). Verified: shot B-045-2.png (header, Edited, separator and a leading `Closing …` row during a held save). 2 fix rounds (header overpaint found by screenshot; test cleanup in defer). 2 review P2s on test strength dismissed (only on an already-failing path; the flat-header regression and the cause are both guarded).

## B-012 · Cold start   [done]
Issue: #49
Accept: measure launch with sidebar visible; if first fetch blocks first
paint, render cached last snapshot and refresh in place.
Source: roadmap Tier 3
Done: e45d323fb 826e921ee (1393 tests). Measured, no product change needed (D-087): 4 cold launches, 103 agents, local daemon: sidebar appears at +378–400 ms, list lands at +500–523 ms (~120 ms of "Loading agents…"); the fetch doesn't block first paint, so no snapshot cache. DEBUG-only `LaunchTiming` log category kept for re-measuring (`/usr/bin/log show --predicate 'category == "LaunchTiming"'`). Remote (tunnel) cold start not measured: no autopilot remote host. Not visually verified (measurement only).

## B-013 · Daemon-pushed "surface file" event   [done]
Issue: #50
Accept: an agent calls a leo tool; the daemon emits a file-surfaced event;
Leo badges the row and opens/queues the file.
Old-Question: needs a leo daemon change — request it from the leo agent after
B-004 ships, or wait for you? — I'd pick requesting it after B-004 ships.
Old-Answer: accept your recommendation (requesting it after B-004 ships)
Daemon: contract sent and approved by Evan via the leo agent 2026-09-24 (D-086); leo is building it, no restart, release at Evan's call.
Question: architecture may be wrong — decode, incarnation-keyed badge, Surfaced Files menus, ⌥⌘O and the path/regular-file/size/SFTP-timeout hardening all passed review, but AUTO-OPENING a file when the agent's tab is focused failed review 4 times running, each fix exposing a new race: new incarnation opening in an old tab; stale stat replacing a newer file; then a queued open always dropped and a closed pane reopening (commits 30fe234bf..69b736464, reverted in f3e8d36b3). I'd pick dropping auto-open: badge only, and you open with ⌥⌘O / the row's Surfaced Files menu (calmer, never steals the pane). The rest re-applies from those commits. OK?
Answer: yes — drop auto-open; surfaced files are badge-only, opened with ⌥⌘O / the row Surfaced Files menu; re-apply the rest from 30fe234bf..69b736464
Done: 70a2b21e8 eed22646d 813d4f335 263040196 (1459 tests). Re-applied f3e8d36b3's revert minus all auto-open (D-088): badge only; opens via row ▸ Surfaced Files ▸ or Agents ▸ Open Surfaced File (⌥⌘O, needs a selected row). Pane re-checks the incarnation after the read and after the unsaved prompt; identity and seen ledger keyed by agent + started_at + id; live events ordered by `at` (D-091). Verified: shots B-013-1 (row badge 2), B-013-2-screen (Surfaced Files submenu, screen capture), B-013-3 (menu open → notes.md at line 3, badge 1), B-013-4 (⌥⌘O → plan.py, badge cleared), with a DEBUG `LEO_SURFACE_FIXTURE` on a temporary autopilot-scratch (deleted). Daemon side not released, so fixture only; remote not visually verified. 2 fix rounds (review.concurrency: open-queue identity HIGH, id-only identity, baseline ordering ×3); 2 round-3 P2s dismissed → B-046.

## B-014 · All hosts at once as sidebar sections   [dropped]
Issue: #239
Question: Blocked per D-008 until several remotes are in daily use. Tell me when that's true. I'd pick keeping it blocked.
Note: Previous answer accepted keeping this out of the ready queue; Evan changed the status to blocked on 2026-10-05.
Answer: this is no longer relevant
Dropped: 2026-11-14 — owner answer: "this is no longer relevant"

## B-046 · Surfaced files: keep `at` order through a partial /state merge   [done]
Issue: #51
Accept: a partial baseline appends event-only files as newest, so `[t1, t2(live), t3]` becomes `[t1, t3, t2]` and ⌥⌘O picks t2 (`LeoSurfacedFileIndex.swift:64`). Place event-only files by `at` when merging. Also: a full (20-sent) baseline whose entries are all malformed returns early and leaves stale live files (`:59`); treat it as an empty full baseline. Failing tests first.
Source: B-013 third review (dismissed as non-blocking)
Done: a91e50296 a70d51027 (1463 tests). Event-only files placed by `at` in partial merges (shared rule with live events); an all-malformed full baseline clears stale live files; cleared incarnations leave the 64-slot LRU (D-092). Tests: partial-merge order, ⌥⌘O picks t3 after `[t1, t2(live), t3]` (red on pre-B-046 code), malformed full baseline, cleared-incarnation bound. Not visually verified: index-only change, no UI change. 1 fix round (review.concurrency LOW: empty cleared entry held an LRU slot); round 2 clean.


## B-047 · One tab per agent — sidebar and palette focus the existing tab   [done]
Issue: #52
Why: Clicking an agent row, or choosing an agent in the palette (Choose Agent… / ⌘T picker), goes to that agent's open tab instead of attaching a duplicate. Serves "Everything through Leo" (no hunting for an agent's tab) and "Keyboard-first".
Accept: With a tab already attached to agent X, clicking X's row (highlighted or not) selects that tab and focuses its terminal, and the tab count stays the same; the same happens when X is chosen from the palette, including when the tab is in another window (that window comes forward); with no tab open for X, clicking or choosing X attaches a new tab as it does today; ⌘-click on a row and ⌘-Return in the palette force a new tab (Safari convention; shown in the menu or tooltip); the row's tab-count glyph is removed (Evan approved the removal 2026-09-24); tests cover the lookup for each entry point, plus a screenshot from the isolated debug build using autopilot-scratch.
Out: Closing or merging duplicate tabs that already exist (focus the most recently used one); changing Split (⌘D), which still attaches a new split; any per-agent limit enforced by the daemon.
Source: Evan (/feature, 2026-09-24)
Inbox: 20260925T002247437461Z-47b2bf9d#1
Done: d403a2c9a (1477 tests). Row click and palette choice (⌘T, Choose Agent…) focus the agent's open tab via B-006's lookup (host + name, most recent); ⌘-click / ⌘↩ / row menu "Attach in New Tab" force a new tab; tab-count glyph removed (D-020 superseded); decisions D-093. Verified: shots B-047-1 (scratch attached in its own window), B-047-2 (row click from the other window brings that window forward; still one tmux client, no new window). Palette path and ⌘↩ not visually verified (peekaboo dismissed the palette on refocus) → B-048. Review clean, 0 fix rounds.

## B-048 · Verify palette ⌘↩ vs Toggle Full Screen   [done]
Issue: #53
Accept: in the isolated debug build, the agent palette's ⌘↩ opens a new tab for the chosen agent and does not toggle full screen (the main menu's Toggle Full Screen is also ⌘↩; `LeoAgentPalettePanel.swift:120` intercepts in performKeyEquivalent). Also confirm ⌘-click on an already-selected row leaves it selected. Add a test if either is wrong. Screenshot with autopilot-scratch only.
Source: B-047 implementer report (unverified in the GUI)
Done: e13738b88 0604cc27f 5bd615a31 (1497 tests). Palette ⌘↩ was already correct: it opens a new tab, also when the agent has one, and never toggles full screen (shots B-048-2, -3). The sidebar ⌘-click was broken: it deselected the row and opened no tab, because the List toggled the selection and SwiftUI tap gestures don't fire in non-key windows. Fixed with a required selection and `LeoRowClickCatcher`; double-click and the Attach button now act exactly once; decisions D-094. Verified: the double-click attaches once (B-048-1), the row stays selected after a ⌘-click (checked in this run), and the palette ⌘↩ forces a new tab (B-048-3). The ⌘-click attach itself was not visually verified, because peekaboo's synthetic ⌘-clicks don't reliably reach the app; end-to-end tests post real mouse events to a non-key window instead. 2 review fix rounds.

## B-051 · Bug — working agents show "Finished" (suspected subagents)   [dropped]
Issue: #54
Why: The status badge has to be trustworthy or the attention model means nothing. Serves "Calm, attention-driven: never invent a state".
Accept: Reproduce on autopilot-scratch with a scripted turn that starts a background subagent, then record the SSE attention events and the row's state over time; name the root cause (app mapping vs daemon hook semantics) with that trace as evidence; if it's app-side, fix it test-first with a failing test that replays the trace; if it's daemon-side, write the contract change (e.g. keep `working` until SubagentStop / background tasks finish) as a spec and block on Evan.
Out: Adding app-side heuristics that override daemon state; Codex/opencode subagent detection.
Source: Evan (/feature, 2026-09-28)
Inbox: 20260928T193703549149Z-2d2188b3#1
Question: Approve this daemon contract change and send it to the `leo` agent? I'd pick: hold `working` on non-empty `pending.tasks` (incl. dev servers/watchers) — "A supervised claude `turn.complete` with non-empty `pending.tasks` holds `working` like the subagent/dispatch hold, with additive `outstanding.tasks = Σ pending.tasks`. The hold drops at the next `turn.start`, session.end, interrupt or stop; that turn's own completion decides again. `pending.wakeups` never hold. `pending` is per turn.complete, never carried over." Alternative: exclude never-ending task types (e.g. `monitor`). App needs no change (badge mirrors attention.state). Evidence (daemon 0.41.0, autopilot-scratch): background `sleep 90` → SSE finished at 17:37:47 while the process lived; working/finished only when it exited at 17:39:16 (~89 s wrong). Cause: daemon internal/observe/bridgefeed.go ~L294 calls AdvanceBridge(finished) without reading ev.Pending. Background *subagent* not reproduced live (native Agent gated on scratch); also say whether to unlock that live scenario. Spec + trace: .autopilot/bugs/B-051/. Work kept on autopilot-shelved/B-051.
Answer: accept your recommendation (hold `working` on non-empty `pending.tasks` (incl)
Dropped: 2026-11-14 — owner, in session: "drop B-051 too"

## B-052 · Attach tabs are titled with the agent's name   [done]
Issue: #55
Why: Tabs should tell you which agent is inside at a glance, so you don't have to click through them. Serves "Everything through Leo" (no hunting for an agent's tab).
Accept: A tab attached to agent X shows "X" as its tab and window title, whatever the terminal inside sets via OSC; with splits, the title follows the focused split's agent; a title the user sets with Ghostty's Change Title… still wins; non-attach tabs (start page, plain shells) keep Ghostty's normal title; the name stays after reattach or an agent restart; tests cover the title source for each case, plus a screenshot from the isolated debug build using autopilot-scratch only (tab bar showing "autopilot-scratch").
Out: Status badges or icons in the tab; showing the terminal's own title alongside the name (autopilot may put it in the tooltip); renaming agents.
Source: Evan (/feature, 2026-09-28)
Inbox: 20260928T193739823707Z-618b4900#1
Done: ee274b7f9 (1513 tests). The focused surface's agent name drives the tab and window title through `LeoTabTitleSource`; OSC titles are ignored for attach tabs; Change Tab Title… and Change Terminal Title… still win; splits follow the focused split's agent; decisions D-095. Verified: shots B-052-1 (tab and window read autopilot-scratch while Claude and tmux set their own titles; the start tab keeps 👻 Ghostty), -2 (Change Tab Title… "my-tab" wins), -3 (clearing it restores the name), -4 (the name persists after an agent restart), -5 (the reattached tab is named). Change Terminal Title… and split focus are covered by tests only. Review clean, 0 fix rounds. Reattach-in-place gap → B-053.

## B-050 · First attach fills the start-page tab   [done]
Issue: #56
Why: Opening your first agent shouldn't leave an empty start-page tab behind. Serves "Mac-native" (Safari fills a blank tab rather than opening a new one) and "Calm".
Accept: With only the start page open in the key window, clicking a sidebar row, choosing from the palette, or Agents ▸ Attach attaches in that tab instead of adding one, so the tab count stays 1; this only happens while the start tab is still untouched (no typing, no editor or browser pane), otherwise a new tab opens as today; ⌘-click / ⌘↩ still force a new tab; tests cover each entry point, plus screenshots from the isolated debug build using autopilot-scratch only (before and after the first attach, one tab).
Out: Reusing start-page tabs in other windows; changing what the start page shows; Split (⌘D).
Source: Evan (/feature, 2026-09-28)
Inbox: 20260928T193703430864Z-eed13c51#1
Done: 6875f2be7 14951a372 (1534 tests, twice). An attach into a lone untouched start tab fills it; if the agent already has a tab, that tab is focused and the start tab closes; decisions D-096. Fixed an existing bug: the untouched check used pane view refs that always exist. Verified: shots B-050-1 → -2 (a double-click in a start-only window attaches in place; one tab, same window), -3 → -4 (a row click from a fresh start window jumps to scratch's window and the start window closes; still one tmux client). ⌘-click, a touched start tab, and Agents ▸ Attach are covered by tests only. 1 fix round: the new integration suite showed real windows that stole key status from GhosttyAttachTabHostFocusTests; it now builds them hidden.

## B-049 · Click a row to open its agent; ask before starting a stopped one   [done]
Issue: #57
Why: One click on any sidebar row takes you into that agent, so there's no hover button to aim for. Serves "Everything through Leo" and "Mac-native" (a row is the target, like Finder or Mail).
Accept: The hover "Attach" button is gone from rows (the context menu keeps Attach, Attach in New Tab and Start); a single click on a running agent with no open tab attaches a new tab, and a click on one with a tab still focuses that tab (B-047), with ⌘-click still forcing a new tab; a click on a stopped agent shows a sheet "Start <name>?" (Start / Cancel), and Start starts it through the daemon then attaches once it reports running, while Cancel leaves the agent and tabs untouched; arrow keys still only select and Return acts like a click; tests cover each click path, plus screenshots from the isolated debug build using autopilot-scratch only (row without the button, the start prompt, the attached tab after Start).
Out: Auto-starting without asking; changes to Split (⌘D) or the palette's behaviour for running agents; restart/stop flows; errored-agent recovery beyond showing the same prompt.
Source: Evan (/feature, 2026-09-28)
Inbox: 20260928T193634323347Z-31fbe8d8#1
Done: a9dbf4e11 11930305f cf5025227 (1566 tests). The hover Attach button is gone. A single click opens a running agent: it focuses the agent's tab, or attaches (filling a lone start tab). A non-running agent gets a "Start <name>?" sheet, and the attach happens only once the daemon reports it running. Return acts like a click, arrows only select, and the row has an "Open" accessibility action; decisions D-097. Verified: shots B-049-1 (no button), -2 (the Start prompt), -3 (a single click on running scratch attaches in place), -4 (Start → attached once running); Cancel via Escape left the agent stopped with no tab. The "Starting…" state wasn't captured, and VoiceOver wasn't exercised. 2 review fix rounds (row identity across a re-sort; accessibility).

## B-053 · Reattach after an agent restart refills the exited tab   [dropped]
Dropped: superseded by the tab-bar removal (D-098, D-101); in-place reattach after a restart is part of B-056.
Issue: #58
Accept: After an attached agent restarts, its tab shows the "No Agent Attached" placeholder but keeps the agent's name (D-095). A sidebar double-click, Return, or palette choice for that agent should refill that placeholder, and focus it, instead of opening a new tab beside it. Today you get two same-named tabs, one of them empty (seen in B-052 verification, shots B-052-4/-5). ⌘-click / ⌘↩ still force a new tab. Test the lookup (an exited placeholder carrying the agent's name counts as that agent's tab). Screenshot with autopilot-scratch only.
Source: B-052 verification

## B-059 · Keyboard switching between rows   [done]
Issue: #64
Why: principle 1 (keyboard-first; every action has a shortcut and a menu item)
Accept: the old tab shortcuts are remapped to rows (⌘1–⌘9 select the Nth visible row, ⌃Tab/⌃⇧Tab or ⌘⇧]/[ go to the next/previous row, ⌃⌥⌘J still jumps to the next agent that needs you); each has a Window-menu item; the shortcuts skip collapsed sections; tests cover each shortcut
Out: user-configurable bindings beyond Ghostty's keybind config
Source: Evan (/vision revision, 2026-09-28)
Done: c6afa4ca1
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-059-10.png (plus B-059-11/15/16/18); full suite 3871 pass

## B-178 · Hidden Close checks every pane of the kept tree   [dropped]
Issue: #182
Why: B-177 review: hidden-row Close could check needsConfirmQuit on every pane of the kept tree, not just the row's own (cheap guard; a cross-window Move Split via B-110 might yield an all-row tree); also fix the discardKept doc wording
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-177)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-179 · Tighten aRowWithABusySplitBesideItIsNeverKeptForCloseToKill   [dropped]
Issue: #183
Why: B-177 review: its last two lines check nothing (the row is already gone); drop them or assert there's no sheet; add a LeoLiveSurfaces unit test pinning "a kept tree is only a lone row"
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-177)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-180 · Terminals row context menu shows key equivalents   [dropped]
Issue: #184
Why: B-177 review: menu items show no ⌘D, ⇧⌘D, ⌘W hints (P1); add display-only ones if SwiftUI's contextMenu supports them
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-177)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — cosmetic; main-menu shortcuts already synced

## B-181 · Rename Terminal sheet hangs from the title bar   [dropped]
Issue: #185
Why: B-177 verify: the Rename sheet appears centred in the window rather than attached as a sheet from the title bar (HIG)
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-177)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — sheet placement polish only

## B-183 · Clearing a row name can drop a just-arrived OSC title   [done]
Issue: #187
Why: B-177 review: clearing a name within 75 ms of an OSC title can drop that newer title (upstream race)
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-177)
Done: f310bee07
Verified: not visually verified — 75 ms coalescing race; integration test through the real SurfaceView and sidebar label failed before the fix; full suite 3872 pass

## B-184 · Drive row-menu Split in GUI verification   [dropped]
Issue: #188
Why: B-177 verify: menu Split wasn't driven in the GUI (it opens the palette with real agents listed); tests cover it — find a safe GUI path (e.g. filter to autopilot-scratch)
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-177)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — verification note; tests cover row-menu Split

## B-185 · Keep the "may have been created" warning across a same-host retry   [dropped]
Issue: #189
Why: B-176 review: add .removeDuplicates() on the selectedHost stream — retry() re-selects the same host, which clears the warning
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-176)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — obsolete; LeoHostSelection deleted in a87b3b0db

## B-186 · Late spawn result message wording   [dropped]
Issue: #190
Why: B-176 review: reword to "Connection changed; the agent was created on X" (a same-host retry also bumps the generation, and the daemon reported success); prefix late spawn errors with the host's name
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-176)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — wording nit

## B-187 · "Not connected to X yet" after a failed tunnel   [dropped]
Issue: #191
Why: B-176 review: drop "yet" when the tunnel has failed for good; pass daemonHost: .local explicitly at LeoRuntime.swift:246
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-176)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — wording nit

## B-188 · LeoAgentActions.spawn enforces the expected host itself   [done]
Issue: #192
Why: B-176 review: guard hostSelection.selected == expectedHost inside spawn, not only via the disabled Create button
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-176)
Done: no code change — already satisfied: LeoAgentActions.spawn(_:on:) resolves the target host's daemon via clients.daemon(for: host) and refuses with "Not connected to <host> yet"; a87b3b0db deleted LeoHostSelection, so a selected/expected mismatch can't happen (D-300; LeoAgentActionsTests, LeoWorktreeSpawnTests)

## B-189 · Stricter owner/repo and branch validation in the New Agent sheet   [dropped]
Issue: #193
Why: B-176 review: ownerRepo per segment ([A-Za-z0-9._-], no leading "-", not "."/"..") — real fix belongs in leo's ValidateRepo (ask the leo agent); catch more invalid branch names inline ("feat/.x", "a.lock/b", bare "@")
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-176)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — duplicates the daemon's repo validation; SpawnValidation already requires owner/repo

## B-190 · New Agent in Worktree sheet layout   [dropped]
Issue: #194
Why: B-176 verify: Host and Repository rows are tight and the branch hint sits under the label column
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-176)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — layout nit, no clipping evidence

## B-191 · anEmptyNameRestoresTheLiveTitle flakes under load   [dropped]
Issue: #195
Why: B-111 verify: LeoTerminalRowMenuIntegrationTests/anEmptyNameRestoresTheLiveTitle failed once under load (line 161 eventually-timeout on the "  " case); not in verify.md's known-flake list
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-111)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-192 · Template-list tests use the shared fakes throughout   [dropped]
Issue: #196
Why: B-112 review: LeoTemplateListTests.swift:114 builds its LeoCLI fake by hand (use .recordingForTests(runner:)); GatedTemplateProcess(gated: false) at :110 doubles as a plain remote fake — give LeoRecordingTemplateRunner a status: parameter, or merge the two gated fakes (LeoAgentActionsTests.swift:318, LeoTemplateListTests.swift:136) into the shared support file
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-112)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-193 · verify.md: New Agent sheet driving tips   [dropped]
Issue: #197
Why: B-112 verify: the Agents > New Agent… menu click never landed; the sidebar "+" button worked, and a sheet popup can be clicked with see --json + click --on <elem> --snapshot <id>
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-112)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-194 · Host-selection runner has no real-runner default   [done]
Issue: #198
Why: B-112 note: LeoRuntime.hostSelectionRunner and LeoHostSelection.init still default to the real runner (host-selection ssh); inject it like the template runner
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-112)
Done: 647e19821
Verified: not visually verified — no UI change (default parameter values only); full suite 3872 pass

## B-195 · closingAHiddenRowGivesNothingOnScreenItsSlot flakes under load   [dropped]
Issue: #199
Why: B-112 verify: LeoTerminalRowsIntegrationTests/closingAHiddenRowGivesNothingOnScreenItsSlot hit its 5 s eventually timeout once at load 120
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-112)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-196 · Strengthen aDisplacedStartScreenSurfaceIsFreed   [dropped]
Issue: #200
Why: B-113 review: its placeholderSurfaceIDs check is always true (inserted synchronously) and doesn't prove the overlay mounted; assert the start-screen button/hosting view is in the hierarchy, or reword the doc comment
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-113)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-197 · Test start-screen per-button wiring   [dropped]
Issue: #201
Why: B-113 review: LeoPlaceholderView.swift:61-66 { buttonActions.perform(button) } could regress to a fixed button unnoticed; extract a tiny testable helper. Also fix the leftover "terminal drawer" in LeoStartScreenState.swift:10's doc comment
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-113)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-198 · openPicker closure holds the SurfaceView strongly   [dropped]
Issue: #202
Why: B-113 review: TerminalView.swift:200 (pre-existing) captures the SurfaceView strongly; capture only its id, per the never-hold-the-surface rule
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-113)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-199 · Quick Terminal button re-opens the panel instead of closing it   [done]
Issue: #203
Why: B-113 verify: clicking a Quick Terminal button while the panel is up re-opens it (resign-key autohide, then toggle); only View > Quick Terminal closes it. Predates B-113
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-113)
Done: none (dismissed; 91ab8efab + revert 57d57df29 on autopilot-shelved/B-199)
Verified: 3/3 plain global clicks close the panel on unfixed code; AX focus then click reproduces the re-open (.autopilot/shots/B-199-t2-b-after.png, B-199-t4-c-after-click.png)

## B-200 · Single-instance test hardening (kqueue copy test, LeoTestChild reaping)   [dropped]
Issue: #204
Why: B-118 review: waitForExitStillWaitsOnACopyOfThisBundle's asked == pid needs registration within 1 s of spawning /bin/sleep 1 — use sleep 60 + kill from the isCopy stub (QuittingHolderTests.swift:309); LeoTestChild.isRunning marks reaped on waitpid -1/EINTR, which can leak a sleep 60 child — set reaped only on result==pid or ECHILD (TestSupport.swift:174); dedupe the test realPath with LeoSingleInstance's (QuittingHolderTests.swift:491)
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-118)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-201 · Single-instance Info.plist open hardening   [dropped]
Issue: #205
Why: B-118 review: add O_NOCTTY (and optionally O_NOFOLLOW) to the Info.plist open (LeoSingleInstance.swift:285); URL(fileURLWithPath:isDirectory: false) in isMainExecutable to skip a stat (:270)
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-118)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-202 · Single-instance: close the same-bundle pid-reuse case   [dropped]
Issue: #206
Why: B-118 security review: a marked pid reused by another live Leo of this bundle is still waited on; compare pbi_start_tvsec with a timestamp written with the mark
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-118)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-203 · Release-retry log: comment wording and total wait   [dropped]
Issue: #207
Why: B-119 review: LeoSingleInstance.swift:466-467 "only this line tells the two apart in the field" overstates — say it names the pid so the two can be told apart; optionally include the total wait (N × releasePauseMicroseconds) in the log line
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-119)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-204 · LeoTerminalRowsIntegrationTests focus flakes   [done]
Issue: #208
Why: Recurring under load this run: closingARowsPaneHandsTheRowToTheNextFocusedPane (:748 focusMatchesSelection, B-119 verify), closingAHiddenRowGivesNothingOnScreenItsSlot (B-112 verify), 4 failures in B-118's implementer runs; each passed on rerun. Find the shared timing assumption and make them deterministic
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-119)
Done: 27cb8ef72, d0e14f330 (merge d4728028b)

## B-205 · Rewrap LeoSingleInstance doc comment line 453   [dropped]
Issue: #209
Why: B-120 review: the line is 82 chars where the rest of the block is 76 or fewer; cosmetic
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-120)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-206 · LeoTestProcessTests errno capture and gone() doc wording   [dropped]
Issue: #210
Why: B-121 review: capture kill() result and errno into locals before #expect at LeoTestProcessTests.swift:29 so the macro can't clobber errno; gone() doc comment (LeoSingleInstanceTestSupport.swift:162) should say "checked at hand-out" (a check-to-use window remains)
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-121)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-207 · LeoFirstAttachWindowSizeTests tidy-up   [dropped]
Issue: #211
Why: B-122 review: use configuredContentSize(of:) in the two existing B-097 tests (LeoFirstAttachWindowSizeTests.swift:176-178, :217-219); note in the suite doc that the contentIntrinsicSize tests assume the host config doesn't set window-maximize; add a disabled-state check after a real Reset Window Size (apply())
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-122)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-208 · UpdateDelegateTests StubUpdater downloads can be let   [dropped]
Issue: #212
Why: B-123 review: the setter is never used; make it a let with a getter-only override (style)
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-123)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-209 · closingTheShownRowsPaneHandsTheRowToTheNextFocusedPane flakes   [dropped]
Issue: #213
Why: B-123 implementer saw it fail once in a mutation run; passed elsewhere. Same family as the LeoTerminalRowsIntegrationTests focus flakes item
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-123)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-210 · testSelectionFocusChange uses a bare XCUIApplication()   [dropped]
Issue: #214
Why: B-125 review: it misses -ApplePersistenceIgnoreState and the isolated config/defaults of ghosttyApplication(), and since it now calls launch() it can restore the debug bundle's saved windows (predates B-125); also document that launch() terminates any running debug Leo before relaunching
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-125)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-211 · AppDelegate update-order comment overstates the test   [dropped]
Issue: #215
Why: B-126 review: AppDelegate.swift:324-326 says the order "is pinned by UpdateLaunchSequenceTests", but the test pins only the order inside the helper; reword to "The order inside UpdateLaunchSequence is pinned by UpdateLaunchSequenceTests; keep these steps routed through it."
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-126)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-212 · Appcast refresh note: command for the highest sparkle:version   [dropped]
Issue: #216
Why: B-127 verify: the doc says to set newestVersion to the highest <sparkle:version> but gives no grep one-liner to find it
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-127)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-213 · Check for Updates… while the permission question is pending: polish   [dropped]
Issue: #217
Why: B-128 verify/review: with every terminal window minimized it opens a new window instead of restoring one; it opens the window but not the popover, so a second click on the pill is needed; docs/leo/ci.md's B-128 bullet should mention it opens a window
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-128)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — rare minimised-window edge case

## B-214 · Permission popover says Ghostty, not Leo   [dropped]
Issue: #218
Why: B-128 verify: the popover body says "Ghostty can automatically check…"; branding copy
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-128)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — duplicate of B-218

## B-215 · Release-side guard for SUAllowsAutomaticUpdates   [dropped]
Issue: #219
Why: B-129 review: the new UpdatePolicyTests check returns early outside Debug, so nothing asserts SUAllowsAutomaticUpdates stays absent in Release (a leak would silently disable auto-install for shipping users); add the else branch expecting nil (UpdatePolicyTests.swift:109-115)
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-129)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-216 · Debug update-found alert shows a live-looking Install Update button   [dropped]
Issue: #220
Why: B-129 verify: Sparkle's Debug update alert still shows Install Update (gated to dismiss by B-115); relabel or disable it in Debug
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-129)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — debug-only alert

## B-217 · About tests: real About-window check and shared menu walker   [dropped]
Issue: #221
Why: B-130 review: theAboutWindowNamesLeo only checks AboutView.appName == "Leo" (would pass if the view went back to Text("Ghostty")) — scan or host the view; LeoAboutMenuTests duplicates LeoNoTabBarTests' menuItems walker — share it
Accept: fixed or explicitly dismissed with a reason; suite green
Source: autopilot polish (B-130)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-223 · Bundled ghostty CLI test: isolate cwd and profile output   [dropped]
Issue: #227
Why: B-220 review: LeoBundledGhosttyCLITests runs its child with LLVM_PROFILE_FILE stripped and an inherited cwd, so a coverage build can drop default.profraw into Contents/MacOS and break the bundle seal — set currentDirectoryURL to a temp dir and/or LLVM_PROFILE_FILE=/dev/null
Accept: B-220 review: LeoBundledGhosttyCLITests runs its child with LLVM_PROFILE_FILE stripped and an inherited cwd, so a coverage build can drop default.profraw into Contents/MacOS and break the bundle seal — set currentDirectoryURL to a temp dir and/or LLVM_PROFILE_FILE=/dev/null
Source: autopilot polish (B-220)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-224 · Bundled ghostty CLI test: deadline on the child process   [dropped]
Issue: #228
Why: B-220 review: readDataToEndOfFile/waitUntilExit have no deadline, so a hung child hangs the run instead of failing — add a terminate deadline like LeoProcessRunnerTests.timeoutTerminatesProcess
Accept: B-220 review: readDataToEndOfFile/waitUntilExit have no deadline, so a hung child hangs the run instead of failing — add a terminate deadline like LeoProcessRunnerTests.timeoutTerminatesProcess
Source: autopilot polish (B-220)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-225 · Check release signing with the Contents/MacOS/ghostty symlink   [dropped]
Issue: #229
Why: B-220 verify: release signing and notarization with a symlink in Contents/MacOS are untested (ad-hoc codesign --deep --strict passes); watch the next CI release build or add a CI codesign --verify --strict check
Accept: B-220 verify: release signing and notarization with a symlink in Contents/MacOS are untested (ad-hoc codesign --deep --strict passes); watch the next CI release build or add a CI codesign --verify --strict check
Source: autopilot polish (B-220)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — release signing exercised by every release since B-220

## B-226 · CI script-tests guard: tighten the step match   [dropped]
Issue: #230
Why: B-221 review: the guard is satisfied by `run-tests.sh --list` or a DIR argument and ignores job-level continue-on-error — require nothing after run-tests.sh on the matched line and reject job-level continue-on-error (test_ci-runs-script-tests.sh:96)
Accept: B-221 review: the guard is satisfied by `run-tests.sh --list` or a DIR argument and ignores job-level continue-on-error — require nothing after run-tests.sh on the matched line and reject job-level continue-on-error (test_ci-runs-script-tests.sh:96)
Source: autopilot polish (B-221)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-227 · Release path runs the CI script tests   [done]
Issue: #231
Why: B-221 review: leo-release.yml calls only leo-build, so a tag on a commit that skipped main (or while main's leo-ci was red) can release without the script tests — have leo-release call leo-ci (workflow_call) or have leo-build run run-tests.sh first
Accept: B-221 review: leo-release.yml calls only leo-build, so a tag on a commit that skipped main (or while main's leo-ci was red) can release without the script tests — have leo-release call leo-ci (workflow_call) or have leo-build run run-tests.sh first
Source: autopilot polish (B-221)
Done: a7801243f
Verified: actionlint on leo-*.yml exit 0; run-tests.sh 24/24 incl. new test_release-runs-ci.sh (failed 2/3 before fix); not run on GitHub (nothing pushed)

## B-228 · run-tests.sh pins /bin/bash   [dropped]
Issue: #232
Why: B-221 review: run-tests.sh:43 runs `bash "$t"` from PATH, so Homebrew bash 5 could hide bash 3.2 incompatibilities — pin it to /bin/bash
Accept: B-221 review: run-tests.sh:43 runs `bash "$t"` from PATH, so Homebrew bash 5 could hide bash 3.2 incompatibilities — pin it to /bin/bash
Source: autopilot polish (B-221)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-229 · sparkle-key-check: missing-key detection without PlistBuddy wording   [dropped]
Issue: #233
Why: B-222 review: sparkle-key-check.sh's missing-key detection matches PlistBuddy's English `":SUPublicEDKey", Does Not Exist` text; if macOS changes it the script falls back to the generic "could not read" error (accurate but less specific) — consider `plutil -extract` or an exit-code-based check
Accept: B-222 review: sparkle-key-check.sh's missing-key detection matches PlistBuddy's English `":SUPublicEDKey", Does Not Exist` text; if macOS changes it the script falls back to the generic "could not read" error (accurate but less specific) — consider `plutil -extract` or an exit-code-based check
Source: autopilot polish (B-222)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — fallback message already accurate

## B-230 · Focus tests: tear down the palette presentation on failure   [dropped]
Issue: #234
Why: B-131 review: in LeoContentFocusTests presentPaletteForRequest (and the older presentPalette), a failure between present and Escape never invalidates the presentation, so the panel stays a key child window until fixture.close(); a defer'd close/invalidate stops one failure leaking into the next test
Accept: B-131 review: in LeoContentFocusTests presentPaletteForRequest (and the older presentPalette), a failure between present and Escape never invalidates the presentation, so the panel stays a key child window until fixture.close(); a defer'd close/invalidate stops one failure leaking into the next test
Source: autopilot polish (B-131)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-231 · Focus tests: rename the shadowing sidebar local   [dropped]
Issue: #235
Why: B-131 review: `let sidebar = LeoSidebarModel()` in presentPaletteForRequest (~line 148) shadows the fixture's `sidebar: NSView`; rename it to sidebarModel
Accept: B-131 review: `let sidebar = LeoSidebarModel()` in presentPaletteForRequest (~line 148) shadows the fixture's `sidebar: NSView`; rename it to sidebarModel
Source: autopilot polish (B-131)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-236 · Upload error filenames in right-to-left text   [dropped]
Issue: #241
Why: B-232 final review: isolate RTL filenames in the upload error message.
Accept: Once B-232 is landed, improve this upload-error presentation with verification.
Requires: B-232 done (do not build before the feature lands).
Source: autopilot polish (B-232)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — error text already sanitized and isolated (B-020)

## B-237 · Terminal upload errors truncate after four lines   [idea]
Issue: #242
Why: B-232 final review: terminal failure overlay truncates longer error batches.
Accept: Once B-232 is landed, improve this upload-error presentation with verification.
Requires: B-232 done (do not build before the feature lands).
Source: autopilot polish (B-232)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted

## B-238 · Verify close-confirmation hints in isolated GUI   [done]
Issue: #243
Done: no code change — existing B-133 source, independent serial suite 2,072/223 + SwiftLint; actual Right/Left dialog window screenshots B-238-3.png/B-238-4.png, freshly inspected by verifier and root. Earlier parent-window B-238-1/2 captures invalidated.
Why: B-133 verifier found two debug instances and could not safely uniquely target the changed confirmation flow.
Accept: When safe unique debug targeting is available, capture the actual duplicate-name left/right confirmation alert; never drive production or unrelated debug sessions.
Source: autopilot polish (B-133)

## B-239 · Verify adaptive start-screen buttons in isolated GUI   [done]
Issue: #244
Done: no code change — B-138 implementation already satisfied; fresh independent exact-lane suite 2,072/223 + SwiftLint; readable horizontal actions at 800pt and vertical fallback at 420pt, screenshots B-239-1.png/B-239-2.png.
Why: B-138 exact-lane tests passed, but the isolated Debug app bundle could not launch (missing executable); narrow/wide layout lacks visual verification.
Accept: Restore a safe isolated debug build and capture readable horizontal buttons at wide width and vertical fallback below 450 pt; preserve all actions/tooltips; never drive production or real agents.
Source: autopilot polish (B-138)

## B-240 · Vacuous-pass guard on the regrow check   [dropped]
Issue: #245
Why: in LeoSidebarContentMinimumTests.swift (~:99-101) `regrowShown.isEmpty` can pass vacuously; add the `!widening.isEmpty` guard the narrowing check already has
Accept: the widening/regrow per-step check fails when no widening steps were captured
Source: autopilot polish (B-139)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-241 · Absolute per-step content-width floor in the live resize test   [dropped]
Issue: #246
Why: the per-step expected width derives from `sidebarMaximumWidth`, the same function production uses, so both could share an error; add an absolute floor `contentWidth >= contentMinimumWidth - 1` when the window is ≥ 651 pt (LeoSidebarContentMinimumTests.swift ~:123-128)
Accept: each captured step asserts content width against the absolute 450 pt minimum (1 pt tolerance), independent of sidebarMaximumWidth
Source: autopilot polish (B-139)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-242 · `resize` doc comment wording in LeoSidebarContentMinimumTests   [dropped]
Issue: #247
Why: the comment (~:183-185) overstates the capture as what "the display cycle runs before it draws" (it is the earliest layout pass) and uses `--` instead of the file's em dash
Accept: the comment describes the earliest layout pass accurately and uses an em dash
Source: autopilot polish (B-139)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-243 · One terminal-room formula for the sidebar restore cap   [dropped]
Issue: #248
Why: restoreSidebarWidth's floor cap uses the terminal frame width while sidebarSqueezesTerminal/makeRoom use LeoSidebarSplitMetrics.terminalWidth; they agree after layout, but D-058 now has two formulas
Accept: the restore cap and sidebarSqueezesTerminal/makeRoom share one terminal-room computation; behaviour unchanged, tests still green
Source: autopilot polish (B-140)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — internal refactor, no behaviour change

## B-244 · Reset with a narrow default and a side pane shouldn't look like it hides the sidebar   [dropped]
Issue: #249
Why: when the default size is narrow and a side pane is open, Reset Window Size triggers the transient floor-collapse (D-059), which reads as the command hiding the sidebar
Accept: Reset Window Size with a narrow default and a side pane open leaves the sidebar visible (or the collapse is clearly the floor rule, not the command); covered by a test
Source: autopilot polish (B-140)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — speculative; Reset collapse is the documented floor (D-059)

## B-245 · Reset Window Size fills the screen with a wide default   [dropped]
Issue: #250
Why: a 160-col default plus the 420 pt sidebar caps at the 1680 pt screen width, which looks less like a "default" size
Accept: decide and implement how Reset sizes a window whose default plus sidebar exceeds the screen (e.g. leave a margin); covered by a test
Source: autopilot polish (B-140)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — capping Reset at screen width is intended

## B-246 · Non-vacuous final check in aWindowNotYetPresentedReadsNotShownWhileTheAppIsHidden   [dropped]
Issue: #251
Why: its last `#expect(requested.isLeoWindowShown)` passes whatever the hidden state is, because the settled window is on screen
Accept: the final check orders the window out first (so only the hidden-state branch can make it pass), or is documented as a sanity check
Source: autopilot polish (B-141)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-247 · Size-guard late LeoAgentPalettePanels in the stray-window test   [dropped]
Issue: #252
Why: LeoFolderOpenStrayWindowTests exempts a late LeoAgentPalettePanel by type alone
Accept: late palettes are also checked against 500x500, and a doc line says unregistered late palettes go unchecked
Source: autopilot polish (B-142)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-248 · Split the long line in LeoFolderOpenStrayWindowTests   [dropped]
Issue: #253
Why: LeoFolderOpenStrayWindowTests.swift:224 is ~130 chars
Accept: the line is split to the file's usual width; swiftlint clean
Source: autopilot polish (B-142)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-249 · Build LeoAgentPalettePanel lazily   [dropped]
Issue: #254
Why: the palette panel is built up front (defer:false), so every window carries a hidden 640x140 window-server window at the origin
Accept: the palette panel's window-server window is created only when the palette first opens; palette behaviour and tests unchanged
Source: autopilot polish (B-142)
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Dropped: 2026-11-17 — invisible to the user

## B-250 · verify.md note: the 500x500 window at (0,550) is macOS's TUINSWindow   [dropped]
Issue: #255
Why: an untitled off-screen 500x500 window at (0,550) is the system caps-lock/input-source indicator (TextInputUIMacHelper), not Leo's; verifiers keep rediscovering it
Accept: verify.md has a one-line note so window listings ignore it
Source: autopilot polish (B-142)
Dropped: 2026-10-08 — triage 2026-10-07 — duplicate, test/wording follow-up, or speculative hardening

## B-251 · Per-agent turn preview + usage (leo PR #226)   [dropped]
Source: Evan (/idea, 2026-10-07)
Note: Show per-agent turn preview + usage (tokens/cost/context %) from Leo /api/v1 agent_turn_completed + Agent.usage (leo PR #226, spec leo docs/specs/2026-10-06-bridge-observe.md; gate on SSE hello features)
Inbox: 20261007T131748905880Z-2eef5846#1
Dropped: 2026-11-17 — duplicate of B-259 (done)

## B-252 · Show attention.reason (permission/question/elicitation + tool detail) in badges and notifications (leo PR #226)   [dropped]
Source: Evan (/idea, 2026-10-07)
Inbox: 20261007T131749012401Z-0896fd7f#1
Dropped: 2026-11-17 — duplicate of B-258 (done)

## B-253 · Use attention.outstanding + dispatch tree (leo PR #226)   [dropped]
Source: Evan (/idea, 2026-10-07)
Note: Use attention.outstanding + Snapshot.dispatches[] (parent_dispatch_id tree) from leo PR #226 — daemon contract that unblocks B-051 (agent stays working while children run); show dispatch tree
Inbox: 20261007T131749105290Z-fd83296d#1
Dropped: 2026-11-17 — duplicate of B-257 (done)

## B-254 · Live current tool display from current_action kind "tool" (leo PR #226)   [dropped]
Source: Evan (/idea, 2026-10-07)
Inbox: 20261007T131749201355Z-00f58ead#1
Dropped: 2026-11-17 — duplicate of B-260 (done)

## B-255 · Compaction indicator from agent_compaction events + context % (leo PR #226)   [dropped]
Source: Evan (/idea, 2026-10-07)
Inbox: 20261007T131749300167Z-ace5895b#1
Dropped: 2026-11-17 — duplicate of B-261 (done)

## B-256 · Send-prompt box + interrupt/compact/clear buttons (leo PR #226)   [dropped]
Source: Evan (/idea, 2026-10-07)
Note: Send-prompt box + interrupt/compact/clear buttons via operator-only POST /api/v1/agents/{name}/{message,interrupt,compact,clear} (leo PR #226), no tmux typing
Inbox: 20261007T131749391262Z-60e7c4eb#1
Dropped: 2026-11-17 — duplicate of B-262 (done)

## B-263 · Index dispatch children once per tree projection   [dropped]
Note: Tree projection is O(n^2) per agent; use a parent→children index built once per projection
Source: autopilot polish (B-257)
Dropped: 2026-11-17 — projection already indexes parents once

## B-264 · Dispatch tombstone cap survives heavy churn   [dropped]
Note: the 256 ended-id cap can be evicted by heavy churn, so a stale baseline could briefly bring back an ended id
Source: autopilot polish (B-257)
Dropped: 2026-11-17 — speculative eviction edge

## B-265 · Tighten fetchCount bound in dispatchAndSeqOnlyEventsLeaveThePendingActivityWindowAlone   [dropped]
Note: assert == +1 so a lost metadata refresh is caught
Source: autopilot polish (B-257)
Dropped: 2026-11-17 — test tightening with no behaviour at stake

## B-266 · Clicking a dispatch row reveals or jumps to the dispatch   [dropped]
Note: clicking a dispatch row currently does nothing
Source: autopilot polish (B-257)
Dropped: 2026-11-17 — dispatch rows already open on click

## B-267 · Clearer depth indent for dispatch rows   [dropped]
Note: the depth indent and ↳ glyph are low-contrast and subtle; a larger step or guide line would read better
Source: autopilot polish (B-257)
Dropped: 2026-11-17 — cosmetic indent

## B-268 · Same-state needs_input with a newer revision re-notifies   [done]
Issue: #262
Type: bug
Report: Same-state needs_input with a newer revision re-notifies — leo 01be9b40 bumps the attention revision when outstanding subagent/dispatch counts change, so one prompt can notify again and bring back an acknowledged Dock count (acknowledged[agent] keeps the old revision, so a hook→bridge reason refinement can also restore it); violates principle 2 (calm)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-258)
Done: a65a3d650 67741f432
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-268-1.png (fixture shot; bump/Dock/re-notify by tests only)

## B-269 · Invalid UTF-8 SFTP stderr hides the missing-server message   [done]
Issue: #263
Type: bug
Report: Invalid UTF-8 SFTP stderr hides the missing-server message — when server stderr isn't valid UTF-8, the displayed detail reads "<N bytes>" and the status-127 missing-server marker match is hidden, so the "no supported SFTP server" message is missed (VISION 5: failures shown plainly).
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-235)
Done: 3c0134fac
Verified: not visually verified — no autopilot-owned remote host; real-subprocess transport test + unit tests

## B-276 · Terminals section needs a manual scroll on a long sidebar   [idea]
Note: the Terminals section sits at the very bottom of a long sidebar and needs a manual scroll to reach — navigation friction for plain-shell rows (P6)
Source: autopilot polish (B-274)

## B-277 · Show where a dispatch viewer lives on its row   [idea]
Note: a dispatch row looks the same whether its viewer is in the background or visible, so a user can't see where it lives; needs Evan's call on a new indicator (P6, P2)
Source: autopilot polish (B-272)

## B-280 · Dropped files keep their source file mode   [idea]
Note: Dropped files land as mode 0600 where the sources were 0644 — a local drop doesn't keep the usual file mode
Source: autopilot polish (B-232)

## B-281 · Name-clash toast covers terminal text until dismissed   [dropped]
Note: Name-clash toast sits over terminal text and persists until dismissed — covers prompt text after a clash
Source: autopilot polish (B-232)
Dropped: 2026-11-17 — cosmetic toast placement

## B-282 · Workspace browser middle-truncates long file names   [dropped]
Note: Workspace browser truncates long names in the middle ("b232-v…ma.txt") — hard to tell similar dropped files apart
Source: autopilot polish (B-232)
Dropped: 2026-11-17 — cosmetic truncation

## B-284 · Agents ▸ New Agent… menu item opens no sheet   [done]
Issue: #273
Type: bug
Report: Agents ▸ New Agent… opens no sheet (same `contentViewController` pattern at `TerminalController+Leo.swift:134`) — the menu path to New Agent does nothing (sidebar "+" works); P1
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-283)
Done: a4f586bde
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-284-w515414.png

## B-285 · Rename, Delete and Manage Hosts menu items may no-op on terminal windows   [done]
Issue: #274
Type: bug
Report: Rename, Delete and Manage Hosts in `LeoAgentMenuActions.swift` lines 39, 68, 74 use the same `contentViewController` pattern — likely silent no-ops on terminal windows (not checked in the app); P1
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-283)
Done: d373c51d2 2c78afaa4
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-285-1.png (Manage Hosts; Rename/Delete by tests only)

## B-286 · Row-level action error clears after ~2 s   [idea]
Note: a row-level `set` error clears after about 2 s (seen on the fixture; pre-existing action-error lifetime or fixture refresh, unconfirmed) — the daemon's message can vanish before it's read; P2
Source: autopilot polish (B-283)

## B-289 · Rendered/Raw toggle crowds the file pane header at ~800 px   [dropped]
Note: the header path/name truncates to "…" at narrower widths
Source: autopilot polish (B-278)
Dropped: 2026-11-17 — narrow-width header polish

## B-290 · Rendered Markdown spacing around tables and nested lists   [dropped]
Note: no visible gap between a table and a following code block, or before a nested list/table
Source: autopilot polish (B-278)
Dropped: 2026-11-17 — Markdown spacing polish

## B-291 · Can't Preview offers Download for remote files but it is untested live   [idea]
Note: only Show in Finder was exercised in the GUI; remote Download path is test-only (P3)
Source: autopilot polish (B-278)

## B-292 · Rendered Markdown hard line breaks show as a space   [dropped]
Note: fidelity: two-space/backslash line breaks render as a space
Source: autopilot polish (B-278)
Dropped: 2026-11-17 — hard breaks already map to newlines

## B-293 · Check the state view's layout when an empty sidebar list sits under it   [idea]
Note: In Loading/Failed/No Agents with a filter hiding terminals, B-148 keeps an empty list mounted under the state view; nobody checked whether it shifts the state view's layout (P6: sidebar renders predictably).
Source: autopilot polish (B-148)

## B-294 · Terminals-section exit may cut the selected row off the same way   [idea]
Note: LeoTerminalsSectionExit.settle reveals on a next-turn hop rather than after AppKit layout, the pattern B-149 fixed; the B-081 landing could leave the selected row clipped (P6).
Source: autopilot polish (B-149)

## B-295 · Disconnected banner and panel error can clip the selected bottom row   [idea]
Note: the disconnected banner and panelError shrink the sidebar list with no reveal trigger, so a selected bottom row can end up partly clipped (P6).
Source: autopilot polish (B-149)

## B-296 · Two sidebar test suites still poll first population with Task.sleep   [idea]
Note: settledTable in LeoSidebarRowSpacingTests and LeoSidebarCommandClickTests, and HeaderProbe.settledHeader in LeoSidePaneTitlebarStyleTests (B-153 review), still poll with Task.sleep; B-150 replaced the same poll in the scroll tests with run-loop turn counting (B-099 turn-counting decision).
Source: autopilot polish (B-150)

## B-300 · iOS Settings: persist unsaved drafts across app termination   [idea]
Note: iOS Settings: persist unsaved drafts across app termination (accepted risk in the 2026-10-24 spec)
Source: owner (/idea, 2026-10-25)
Inbox: 20261024T234538849925Z-41e5f2aa#1

## B-301 · iOS Settings: port the Mac prompt-file choose/create picker to iOS Tasks   [idea]
Note: iOS Settings: port the Mac prompt-file choose/create picker to iOS Tasks (iOS edits prompt_file as a plain form field today)
Source: owner (/idea, 2026-10-25)
Inbox: 20261024T234539191498Z-19a9386a#1

## B-303 · Incremental builds can drop the bundled tmux-256color terminfo   [idea]
Note: the "Leo tmux terminfo" script phase is skipped as up to date after "Resources" re-syncs `terminfo/`, so tmux256ColorEntryIsBundled and tmux256ColorEntryUsesTheLegacyFormat fail on a stale build (CI/test-infra only; no user-visible effect)
Source: autopilot polish (B-157)

## B-305 · iOS agent-browser executor — serve the `browser` client-tools group…   [done]
Issue: #390
Why: Milestone 4 ("Agent Browser, for real"): Mac/iOS parity for the browser tool group. Rank after B-404–B-412 so iOS picks up their LeoKit tools.
Accept: Leo iOS declares and serves the `browser` client-tools group from a WKWebView pane with a per-agent data store and takeover/handoff UI, reusing LeoKit's browser tools (including B-404–B-412 where they exist); backgrounding relinquishes claims cleanly (tested); remote-localhost has a working route or a plain explanation; tests plus a simulator screenshot
Note: iOS agent-browser executor — serve the `browser` client-tools group from Leo iOS (WKWebView pane, per-agent data store, takeover/handoff UI) using LeoKit's LeoBrowserTools/LeoBrowserExecutor/ClientTools client; Mac shipped 04d50cd80, spec docs/superpowers/specs/2026-10-26-agent-browser.md (plan F5). iOS differences: backgrounding suspends the executor (relinquish claims), touch input, no ssh port forward (needs another route to remote localhost)
Source: owner (/idea, 2026-10-26)
Inbox: 20261026T232735230091Z-feeac761#1
Done: 777769817 62bf31eff f2abff2eb 917ba36b8 74ed88f3e c93ac9b3d 3f932ab48 e121cb20f 57aaa0632 (merged in 961f5f8a7; Mac 5009, LeoKit 1898, LeoFeatures 501, iOS browser 8/8). iOS serves the browser group via HTTPS/SSE with takeover/handoff; remote localhost explained, not routed; file tools unsupported on iOS. D-917..D-924.
Verified: not visually verified — simulator screen captures only (/Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-305-1.png)
Reviewed: accepted 2026-11-17 — 961f5f8a7778

## B-312 · Add an iOS simulator + fixture-daemon recipe to verify.md   [idea]
Note: iOS UI changes can't be visually verified, so fixes like B-304 ship on tests alone
Source: autopilot polish (B-304)

## B-313 · Update iOS Machines meters in place instead of rebuilding the row's meter line   [dropped]
Note: less churn on each stats refresh on a busy host
Source: autopilot polish (B-304)
Dropped: 2026-11-17 — no measured problem

## B-314 · Full Leo-browser explanation on browser_tabs and browser_snapshot too   [dropped]
Note: an agent whose first call is one of those sees the shared/cookies/remote-localhost context (Everything through Leo)
Source: autopilot polish (B-307)
Dropped: 2026-11-17 — tool-description polish

## B-315 · Consider renaming Leo browser tools to leo_browser_*   [dropped]
Note: removes any remaining Playwright ambiguity; changes the client-tools wire contract and needs the leo daemon side — revisit only if confusion persists
Source: autopilot polish (B-307)
Dropped: 2026-11-17 — speculative wire-contract rename

## B-316 · Check a 100% Rings stat: "100" may sit tight against the stroke   [dropped]
Note: B-309 shrank the ring hole from 17.5pt to 15pt; unchecked by eye (no screenshot)
Source: autopilot polish (B-309)
Dropped: 2026-11-17 — low-value visual check

## B-317 · Key-window tests all skip on Dionysus while system prompts hold the foreground   [done]
Issue: #293
Type: bug
Report: Key-window tests all skip on Dionysus while system prompts hold the foreground — ⌃C and other key-window tests skip on the CI runner host while a modal UserNotificationCenter alert and universalAccessAuthWarn hold the foreground, so CI never exercises them (found in B-311).
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-311)
Question: couldn't reproduce — a full macOS suite on Dionysus with both universalAccessAuthWarn and UserNotificationCenter up ran 3873/3873, and every .requiresActiveHost test ran (the test host re-activates itself every 20 ms); forcing Finder frontmost first still passed. The skip likely shows only on the CI runner. Reply "B-317: close", or "B-317: <focus-gate-skip: lines from a CI runner log>" to retry, or "B-317: decouple" to let the ⌃C/Return tests send events to the first responder without a key window (changes what they assert; palette/resentKeys tests would still need a key window).
Answer: close
Done: closed — not reproducible (owner)

## B-319 · iOS Agent Appearance rules editor (deferred iOS half of agent…   [idea]
Note: iOS Agent Appearance rules editor (deferred iOS half of agent appearance; Mac has Settings > Agent Appearance; spec docs/superpowers/specs/2026-10-27-agent-appearance.md, daemon routes GET/PUT /appearance/rules in leo v0.64.0)
Source: owner (/idea, 2026-10-27)
Inbox: 20261027T171612866222Z-65d1cc3e#1

## B-323 · config-API writes (incl. PUT /appearance/rules) strip comments from…   [idea]
Note: config-API writes (incl. PUT /appearance/rules) strip comments from leo.yaml; preserve comments on round-trip. Daemon change: PR to blackpaw-studio/leo, reviewed and merged by the leo agent.
Source: owner (/idea, 2026-10-27)
Inbox: 20261027T235417298836Z-e052e28c#1

## B-325 · Edit ▸ Paste may lack ⌘V, so ⌘V in the chat composer may not paste   [done]
Issue: #300
Type: bug
Report: Edit ▸ Paste may lack ⌘V, so ⌘V in the chat composer may not paste — same cause as B-318 (Ghostty's performable paste binding is left out of the menu shortcut lookup); unverified, from reading the code (LeoStandardEditShortcut.swift).
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-318)
Done: 1b4da8c82
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-325-0.png (window; menu ⌘V confirmed by Peekaboo menu listing, composer paste not driven)

## B-326 · iPad hardware-keyboard row switching (B-059 parity)   [idea]
Note: B-059 gave the Mac ⌃⇥/⌃⇧⇥, ⌘1–⌘9 and Window-menu row switching; iPad with a hardware keyboard has none (UIKeyCommand). Mac+iOS rule: the iOS half was deferred.
Source: autopilot polish (B-059)

## B-327 · Remove the stale LeoHostSelection comment and dead LeoDaemonClient.spawn(_:host:)   [dropped]
Note: LeoDaemonClient.swift:48 comment points to the deleted LeoHostSelection; the spawn(_:host:) overload (:19/:70) has no callers — dead code, no user-visible effect
Source: autopilot polish (B-188)
Dropped: 2026-11-17 — dead-code cleanup with no user effect

## B-328 · Mac Rename, Delete and New Agent sheets don't close via SwiftUI…   [done]
Issue: #302
Type: bug
Report: Mac Rename, Delete and New Agent sheets don't close via SwiftUI `dismiss` under `presentLeoSheet` (found in B-324; the Copy sheet was fixed by closing through its window, see LeoCopyAgentSheet `close:`). Fix the same way or fix presentLeoSheet so `dismiss` works.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-28)
Inbox: 20261028T234443650881Z-998cb639#1
Done: 14d25aadf
Verified: not visually verified — screen captures only (Rename/Delete close on Cancel+Esc, New Agent on Cancel; confirm paths by tests)

## B-329 · Mac Agents menu "Set Template" submenu is enabled with no agent row…   [done]
Issue: #303
Type: bug
Report: Mac Agents menu "Set Template" submenu is enabled with no agent row selected — AppKit enables a submenu parent with no action regardless of isEnabled (same bug B-324 fixed for Move To / Copy To by giving the parents actions the window validates).
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-28)
Inbox: 20261028T234444110827Z-5ec96fdf#1
Done: 329891a93
Verified: not visually verified — screen captures only (Set Template disabled with no row; enabled state by unit tests)

## B-330 · there should be some more spacing between stats here (Image #1)   [done]
Issue: #304
Type: bug
Report: there should be some more spacing between stats here [Image #1]
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-28)
Inbox: 20261028T235441329172Z-478c5345#1
Attachments: .autopilot/bugs/B-330/1.png
Done: 5a61f8d9e
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-330-1.png

## B-333 · Ghostty-style splits in terminal windows   [done]
Issue: #305
Why: Splitting a terminal works exactly like Ghostty — ⌘D / ⇧⌘D split straight into a new shell in the same working directory, no picker.
Accept: with a Terminals row shown, ⌘D splits right and ⇧⌘D splits down into a new shell in the focused pane's cwd; Ghostty's split navigation (⌘[ / ⌘], ⌥⌘arrows), equalize and resize keybinds work; closing a split pane hands focus to its neighbor; the row keeps its split layout when you switch away and back
Out: mixing agents and shells in one split layout (B-058 stays parked); saved layouts; iOS
Source: owner (/feature, 2026-10-28)
Inbox: 20261029T010346303681Z-5551ad6c#1
Done: 11bf35fa5
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-333-3.png (split right; B-333-4.png split down; busy-pane confirm by tests only)

## B-332 · Restore terminals across launches (Ghostty parity)   [done]
Issue: #306
Why: Quitting and reopening Leo brings back your Terminals section as you left it, matching Ghostty's own window-save-state restore, so you don't rebuild your shells by hand each launch.
Accept: terminals open at quit reappear in the Terminals section on relaunch, in the same order with the same titles and split layout; each restored terminal starts a fresh shell in its last working directory (home if it no longer exists); a terminal closed before quit doesn't come back; behaviour follows Ghostty's window-save-state setting (reuse its TerminalRestorable machinery where possible)
Out: scrollback or terminal contents (Ghostty doesn't restore them either); keeping running processes alive; agent panes (they reattach via tmux); iOS
Source: owner (/feature, 2026-10-28)
Inbox: 20261029T010236033957Z-36f72010#1
Done: 91b61c44d
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-332-10.png (restored after relaunch; before quit B-332-7/9; cwd/home fallback and rename by tests only; restores only via "Quit and Keep Windows" when the system closes windows on quit)

## B-331 · Collapsible dispatch rows in the sidebar   [done]
Issue: #307
Why: Lets the sidebar show just the top-level agents when subagent/dispatch rows get noisy, while keeping them one click away.
Accept: an agent row with dispatch children shows a disclosure chevron that collapses/expands just its dispatch rows; a "Hide Subagents" toggle (View menu, with shortcut) collapses or expands them all at once; a collapsed parent still shows its Working state and a count of running dispatches; collapse state persists across relaunch
Out: auto-collapsing finished dispatches; changing dispatch row content/indent (B-267); iOS — Mac sidebar only for now
Source: owner (/feature, 2026-10-28)
Inbox: 20261029T005956057206Z-1410c522#1
Done: de466ff24
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-331-2.png (collapsed with Working and running count; B-331-1/3 expanded; View menu via menu list; VoiceOver action and tooltip by tests only)

## B-334 · Paste/Copy menu gets ⌘V/⌘C whenever the key is bound to anything   [done]
Issue: #308
Type: bug
Report: Paste/Copy menu gets ⌘V/⌘C whenever the key is bound to anything — with `keybind = super+v=new_window`, Edit ▸ Paste still shows ⌘V and two menu items share the key (LeoStandardEditShortcut.swift:39; same gap in B-318's Copy logic)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-325)
Done: 8b05121bb, 3d2b0d723, 79e5696fe, fe9df3739
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-334-1.png (Paste ⌘V default; B-334-2.png no shortcut with super+v rebound; Copy by tests only)

## B-336 · Make the focused split pane easier to spot   [idea]
Note: B-333 verify: the focused-pane cue is only a hollow vs bar cursor — legible but faint; matters for knowing which split gets keystrokes (Keyboard-first)
Source: autopilot polish (B-333)

## B-337 · Clip the subagent chevron's click area to the name line   [dropped]
Note: B-331 verify: the chevron click-exclusion strip is full row height, so the trailing 23pt of a row with dispatches (including the detail line) no longer selects or attaches on click (Mac-native)
Source: autopilot polish (B-331)
Dropped: 2026-11-17 — superseded by B-345

## B-338 · iOS UI test…   [done]
Issue: #309
Type: bug
Report: iOS UI test LeoMoveTests.testDuplicateAsksForAnOptionalNameThenAddsTheCopy fails on main CI since 0b240ddbe (agent-move UI merge, 2026-10-28) and again on ac11050ab (Leo iOS CI run 41202201931). Assertion at ios/LeoUITests/LeoMoveTests.swift:119: after Duplicate… → name "twin" → Copy, cell "agent.twin" never appears within 10s. Unknown whether Duplicate is actually broken in the app or the test/fixture is wrong; it passed in the chat-first branch's local full-scheme run after fixture fix 24b91fcc2. Find out which and fix; CI should be green.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-10-31)
Inbox: 20261031T131808467645Z-783e5176#1
Question: couldn't reproduce — testDuplicateAsksForAnOptionalNameThenAddsTheCopy passes locally (iPhone 17 Pro, Xcode 26.5) and the whole LeoMoveTests class passes 10/10; it also passes on hosted-runner CI (run 41953539577, 2026-11-05) and the last four main runs are green. No defect found in the app path or fixture; the reported failures came from the old self-hosted runner and look environmental (slow simulator vs the 10s wait), unproven. Reply "B-338: close" to close it, or "B-338: <more detail>" to retry. Work kept on autopilot-shelved/B-338.
Answer: close
Done: closed — not reproducible (owner)

## B-339 · Managed daemon ships with its web API off. On a Mac where Leo.app…   [done]
Issue: #319
Type: bug
Report: Managed daemon ships with its web API off. On a Mac where Leo.app manages the bundled daemon (the laptop), the generated ~/.leo/leo.yaml had no `web:` section, so nothing listened on 127.0.0.1:8370. Every agent's leo_* MCP tools (leo_dispatch etc.) failed with "dial tcp 127.0.0.1:8370: connect: connection refused", and the agent misreported it as "daemon isn't running". Claude attention hooks (POST /api/agent/hook) and the upcoming /api/agent/progress route need that port too. Fix (2026-11-03): manually added web {enabled: true, port: 8370, bind: 127.0.0.1} on the laptop and kickstarted the daemon. Wanted: managed installs get a loopback-only web API by default (daemon default, or the app's managed setup writes it), plus a migration for existing managed configs. Likely touches the daemon repo (PR via the leo agent).
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-05)
Inbox: 20261103T195636106164Z-13f82e96#1
Done: 736a17d24, ab3711f77, 59e4a3761, 2999f9341
Verified: not visually verified — launch step restarts the real daemon, unsafe on Dionysus; 4030 tests green, bundled leo 0.67.0 run against a scratch leo.yaml added loopback web and was idempotent

## B-340 · Moving a stopped agent whose resume transcript is gone spins, then…   [done]
Issue: #320
Type: bug
Report: Moving a stopped agent whose resume transcript is gone spins, then fails with "session_missing". widgeon's record resumes Claude session 8513c333-e795-45a7-bc3f-596b9a1fc19f, but ~/.claude/projects/-Users-evan--leo-agents-widgeon/ has no .jsonl for it (last ran 2026-09-29; likely removed by Claude Code's 30-day transcript cleanup). Preflight is internal/agentmove/job.go:318 checkTranscript (daemon repo). Wanted: detect it up front and offer "move with a fresh session" (or fail fast with a clear message) instead of spinning then erroring. Likely a daemon change (PR via the leo agent) plus the Mac move UI.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-05)
Inbox: 20261103T195636289038Z-51977dcd#1
Done: d74ccc2bc, ba91e697d
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-340-1.png (fixture stale-agent move shows a plain error, no spinner, no Force)
Note: fail-fast + "Move with a fresh session" need the daemon; contract request sent to the leo agent 2026-11-05

## B-341 · Dispatch viewers split the caller's window on app-managed daemons. The…   [done]
Issue: #321
Type: bug
Report: Dispatch viewers split the caller's window on app-managed daemons. The daemon default `defaults.dispatch.viewer.placement` is `pane`, which splits the caller window when it has a pane and <3 live viewers; on the laptop dispatches opened as split panes instead of background windows you switch to from the Leo sidebar. Evan's rule (2026-11-03): always window placement with leoterm. Set manually on Dionysus + laptop. Wanted: managed installs default to `placement: window` (and the app migrates existing managed configs), alongside the managed web-API default bug.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-05)
Inbox: 20261103T200609794532Z-2f365b57#1
Done: d60cdfbcd, 1dd5672dc, 9380313e1
Verified: not visually verified — launch-time config migration, no UI change; 4042 tests green; real leo 0.74.0 `config show` read Placement: window from the edited scratch config

## B-343 · iOS chat: message bubbles sometimes aren't full width. Likely cause:…   [done]
Issue: #322
Type: bug
Report: iOS chat: message bubbles sometimes aren't full width. Likely cause: sending a very tall, narrow image squeezes the chat bubble so it renders really thin.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-05)
Inbox: 20261104T122228255636Z-50f002b2#1
Done: 56ccb4ab0, a82a2ec8e, 1422127bc
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-343-1.png (iOS sim screen capture; 300×3000 and 400×4000 images give near-full-width bubbles; Mac chat not visually verified)

## B-344 · Sometimes when I switch to an agent with the chat open, the chat…   [done]
Issue: #323
Type: bug
Report: Sometimes when I switch to an agent with the chat open, the chat messages don't appear until I try scrolling the chat view.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-05)
Inbox: 20261104T154513337291Z-78d24f9d#1
Question: couldn't reproduce — five Swift Testing cases drove the real LeoChatThreadView in an NSWindow (60 messages per agent, real LeoChatPaneModel, fake client): alpha→bravo switches with the page landing in the same pass or after the empty thread rendered, alpha at bottom or scrolled up, and a fresh remount — all pass, and the scroll-pin reset reads correct. Remaining suspect: SwiftUI `proxy.scrollTo` inside `onPreferenceChange` over a LazyVStack that just swapped content; not covered: full LeoChatPane in a visible key window, uneven-height rows (image/ask-card), live messages arriving mid-switch. Reply "B-344: close" to close it, or "B-344: <more detail>" (does the thread have images or ask cards? were messages arriving during the switch?) to retry. Work kept on autopilot-shelved/B-344.
Answer: close
Done: closed — not reproducible (owner)

## B-345 · Sometimes it requires two clicks on the agent in the sidebar to…   [done]
Issue: #324
Type: bug
Report: Sometimes it requires two clicks on the agent in the sidebar to actually get it to switch to that agent.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-05)
Inbox: 20261104T154822663074Z-3790a2cb#1
Done: 2ba773d59
Verified: not visually verified — changed path needs a row with dispatches (autopilot-scratch has none; real rows would attach real agents); failing-then-passing unit test LeoRowClickCatcherTests; plain-row shot /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-345-1.png
Note: root cause was B-337's full-height chevron click strip; B-337 is covered by this fix

## B-347 · iOS: while you're viewing an agent's chat and that agent sends a…   [done]
Issue: #325
Type: bug
Report: iOS: while you're viewing an agent's chat and that agent sends a message, you still get an unread badge, both on the agent in the list and on the tab bar. No badge should appear for the chat you're currently looking at, since you're already seeing the message.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-05)
Inbox: 20261105T125026187252Z-d813a012#1
Done: e64610753, 8a3393dab, db5c8be6b, 0413bde9c
Verified: not visually verified — no iOS simulator GUI recipe (B-312); reducer tests cover four paths that left an open chat badged; LeoKit 1026, LeoFeatures 445 pass
Note: the plain live case (message arrives with the chat fully open) traced as already exempt; if it still badges on device, it needs an onScreenChanged trace

## B-348 · Mac test fixtures create NSWindow without `isReleasedWhenClosed =…   [done]
Issue: #326
Type: bug
Report: Mac test fixtures create NSWindow without `isReleasedWhenClosed = false`. If a test calls close() on such a window, the window is released twice and the test host can crash on CI (this blocked 0.29.6; the fix in LeoAgentToolbarActivityTests was 8842ad404). Check and fix LeoWindowSessionRegistryTests, LeoSidebarTitlebarStyleTests, LeoTaskBarClickTargetTests, LeoChatFileViewerTests, LeoTerminalsViewportTests, LeoPickerPresentationTests, LeoLaunchPlaceholderIntegrationTests and LeoWindowPickerRouterTests.
Update (2026-11-06): accept your recommendation (land it as is)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-05)
Inbox: 20261105T133834863366Z-4f2a978a#1
Question: land on targeted evidence? The fix is test-only (13 files set isReleasedWhenClosed = false; new LeoTestWindowGuardTests scan found 15 offenders before, 0 after, and passes), and the 13 touched suites pass apart from one untouched test that passes alone. Verify failed only because the full Mac suite can't finish on baseline either: LeoRuntimeFileDropTests fails and the host aborts (ContiguousArrayBuffer index out of range, exit 6), filed as B-355. I'd pick: land it as is. Work kept on autopilot-shelved/B-348.
Answer: accept your recommendation (land it as is)
Done: 5cfe63596, 1d03ef3ac, ac8ce9d31
Verified: not visually verified — test-only change (guard test reproduces: 2 new offenders before, 0 after; full Mac suite 4204 tests, 1 known flake)

## B-349 · the update badge is weird now with the sidebar   [done]
Issue: #327
Type: bug
Report: the update badge is weird now with the sidebar
Update (2026-11-06): retry
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-05)
Inbox: 20261105T234107409652Z-4eb7588d#1
Question: Local `main` is 88 commits behind `origin/main` (8842ad404): the Mac agent toolbar and activity capsule (f43e1c7af and follow-ups) never reached `autopilot`, so this bug's code isn't on the branch. Merging origin/main into autopilot conflicts in LeoAgentRow.swift and LeoRowClickCatcher.swift (B-345's trailingExclusionHeight vs main's bottomExclusion/LeoRowClickRegion). I'd pick: fast-forward local main to origin/main yourself (`git -C ~/.leo/agents/leoterm fetch && git -C ~/.leo/agents/leoterm branch -f main origin/main` or a pull on main), then reply "B-349: retry" — the next preflight merges main into autopilot and a runner resolves the B-345 conflict. Work kept on autopilot-shelved/B-349.
Answer: retry
Attachments: .autopilot/bugs/B-349/leo-paste-20261105-234102-017.png
Done: 486bf611d, 0df90da27
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-349-1.png (dark mode only; light mode not verified)

## B-353 · the time elapsed in the bar at the top is not updated frequently…   [done]
Issue: #331
Type: bug
Report: the time elapsed in the bar at the top is not updated frequently enough when it displays seconds. it should update every second but right now it varies like 1-3 seconds so its weird
Update (2026-11-06): retry
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-05)
Inbox: 20261106T015152303110Z-50ee06ee#1
Question: Local `main` is 88 commits behind `origin/main` (8842ad404): the Mac agent toolbar and activity capsule (f43e1c7af and follow-ups) never reached `autopilot`, so this bug's code isn't on the branch. Merging origin/main into autopilot conflicts in LeoAgentRow.swift and LeoRowClickCatcher.swift (B-345's trailingExclusionHeight vs main's bottomExclusion/LeoRowClickRegion). I'd pick: fast-forward local main to origin/main yourself (`git -C ~/.leo/agents/leoterm fetch && git -C ~/.leo/agents/leoterm branch -f main origin/main` or a pull on main), then reply "B-353: retry" — the next preflight merges main into autopilot and a runner resolves the B-345 conflict.
Answer: retry
Done: 07299f8c9
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-353-1.png (1 Hz tick watched on the sidebar row; capsule/popover share the schedule)

## B-354 · this green is way too intense (Image #2)   [done]
Issue: #332
Type: bug
Report: this green is way too intense [Image #2]
Update (2026-11-06): retry
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-05)
Inbox: 20261106T015521888748Z-4aa922b2#1
Question: Local `main` is 88 commits behind `origin/main` (8842ad404): the Mac agent toolbar and activity capsule (f43e1c7af and follow-ups) never reached `autopilot`, so this bug's code isn't on the branch. Merging origin/main into autopilot conflicts in LeoAgentRow.swift and LeoRowClickCatcher.swift (B-345's trailingExclusionHeight vs main's bottomExclusion/LeoRowClickRegion). I'd pick: fast-forward local main to origin/main yourself (`git -C ~/.leo/agents/leoterm fetch && git -C ~/.leo/agents/leoterm branch -f main origin/main` or a pull on main), then reply "B-354: retry" — the next preflight merges main into autopilot and a runner resolves the B-345 conflict.
Answer: retry
Attachments: .autopilot/bugs/B-354/leo-paste-20261106-015514-377.png
Done: 7edc407da
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-354-1.png (dark; light in B-354-2.png)

## B-346 · Save chat attachments: drag out to Finder and "Download to…"   [done]
Issue: #328
Why: Files in a chat message (images, logs, documents) can be saved anywhere on the Mac without hunting for them on the agent's host — P4 Everything through Leo, P3 Local = remote. Chat companion to B-279.
Accept: dragging a chat attachment (image or file chip) to Finder/Desktop saves a copy there, using file promises so attachments from a remote host download on drop; right-clicking an attachment shows "Download to…", which opens a save panel defaulting to the original filename and writes the file; multiple attachments in one message can each be dragged or downloaded; tests cover the promise/download path for local and remote daemons; shots from the isolated debug build show the context menu and a completed drop.
Out: iOS (it has its own share sheet; a separate item if wanted); dragging whole messages or text; folders; bulk "download all"; progress UI beyond a simple in-flight indicator.
Source: owner (/feature, 2026-11-05)
Inbox: 20261104T234957605872Z-51261d99#1
Done: 12a26cf2e, 8c86a5073, bcdaca1ea, 1391a1bda
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-346-2.png (bubble; B-346-3..6 screen captures show the Download to… menu, save sheet, and chip/image drops in Finder; remote download unit-tested only)

## B-342 · iOS chat image viewer swipes between a message's images   [done]
Issue: #329
Why: When a chat message has several images, opening one shows them all in a full-screen viewer, so Evan can review a batch without closing and reopening each image (mobile-first chat).
Accept: tapping any image in a multi-image message opens a full-screen viewer at that image; swiping left/right pages through every image in that message, in order, with a position indicator (e.g. 2 of 4); a single-image message opens the same viewer with no paging; the viewer dismisses by swipe-down or a close button; shots from the iOS simulator with a fixture message of 3+ images.
Out: paging across different messages; Mac chat; image editing or saving changes; video.
Source: owner (/feature, 2026-11-05)
Inbox: 20261104T122151614541Z-47a1c3a1#1
Done: 2bab3994b, 4da8b4da9, 4949276a3
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-342-1.png (iOS simulator screen capture, 2 of 4; B-342-2..5 show 3 of 4 tall image, 1 of 4, single image, thread after close; drag-dismiss and pinch by tests only)

## B-350 · Edit menu ignores key-table rebinds of ⌘C/⌘V   [idea]
Note: B-334 review: key tables aren't consulted, so Edit ▸ Copy/Paste can still show ⌘C/⌘V while a key table rebinds them (Keyboard-first: no shortcut beats a wrong one)
Source: autopilot polish (B-334)

## B-352 · Word job failures plainly instead of "<code>: " prefixes   [idea]
Note: B-340 review: other agent-move job failures still show a "<code>: " prefix on the daemon message (e.g. branch_diverged); failures should read plainly
Source: autopilot polish (B-340)

## B-355 · LeoRuntimeFileDropTests fails and aborts the Mac test host   [done]
Issue: #333
Type: bug
Report: LeoRuntimeFileDropTests fails and aborts the Mac test host in full-suite runs — the remote image paste test and aSecondPasteReusesTheExistingScratchDirectory fail, then the host dies with ContiguousArrayBuffer.swift:695 Index out of range (exit 6), so ~1800 later tests report failed and a red full suite hides real regressions. Seen on autopilot 77d35ab95 (B-348 verify, 2026-11-06); the paste file name carries a 2026-11-01 timestamp, so it may be date-dependent. Earlier full runs that evening (B-345, B-347) were green.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-348)
Done: 513ac9c8d, 50fc4c72c
Verified: not visually verified — no non-live remote host for a GUI paste; per-paste temp dir unit-tested; full Mac suite 4205 passed, no host abort

## B-356 · First click on a chat attachment in an inactive window should only activate it   [idea]
Note: B-346 review: image/file-chip attachments now accept first mouse, so a first click into an inactive window opens the attachment instead of just activating the window (Mac-native)
Source: autopilot polish (B-346)

## B-357 · Hide the status bar in the iOS image viewer   [dropped]
Note: B-342 review: the clock and the "3 of 4" pill overlap the image edge; set modalPresentationCapturesStatusBarAppearance for a Photos-like full-screen feel
Source: autopilot polish (B-342)
Dropped: 2026-11-17 — already done; image viewer hides the status bar

## B-358 · Reset-zoom titlebar accessory likely sits low in the unified toolbar   [done]
Issue: #334
Type: bug
Report: Reset-zoom titlebar accessory likely sits low in the unified toolbar — `resetZoomAccessory` is a `.right` titlebar accessory like the old update pill was, so it probably misaligns in agent windows (suspected, not checked)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-349)
Done: 2596f13ca
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-358-1.png

## B-359 · Show the update pill in the toolbar's » overflow menu at narrow widths   [dropped]
Note: at ≤640 pt the pill drops out and isn't in the overflow menu, so a narrow window has no visible update entry point (app menu still works) — P2
Source: autopilot polish (B-349)
Dropped: 2026-11-17 — edge case; update still reachable from the app menu

## B-360 · Update popover shows a blank "Version:" line   [dropped]
Note: seen under the debug update fixture; probably a fixture artifact, worth confirming with a real appcast — P1 polish
Source: autopilot polish (B-349)
Dropped: 2026-11-17 — fixture artifact, no real-appcast repro

## B-361 · Activity capsule title truncates at moderate window widths   [idea]
Note: the capsule showed "B353 verify b…" and no elapsed text at the verifier's window width; it should keep the elapsed time visible and truncate the title later — P1 first-party feel
Source: autopilot polish (B-353)

## B-362 · Done task bar is thin and low-contrast in light mode   [dropped]
Note: after B-354 softened the done green (0.55 opacity), the light-mode bar reads faint; fine as calm ambient status, strengthen only if wanted — P2
Source: autopilot polish (B-354)
Dropped: 2026-11-17 — opacity chosen on purpose to calm the bar (B-354)

## B-363 · On iOS, tasks from one agent show in the chat of other agents. A task…   [done]
Issue: #338
Type: bug
Report: On iOS, tasks from one agent show in the chat of other agents. A task should only show in the chat of the agent that owns it.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-08)
Inbox: 20261107T141622663467Z-b32b5d50#1
Done: 71b459eda
Verified: not visually verified — panel needs two agents with live daemon tasks and no UI-test fixture covers it; LeoFeatures 486, LeoKit 1106, iOS app 58 tests pass

## B-364 · (cleanup, follow-up to B-341) Bundled leo is now 0.76.0 (PR #335,…   [done]
Issue: #339
Type: bug
Report: (cleanup, follow-up to B-341) Bundled leo is now 0.76.0 (PR #335, ab72de1f0), whose managed daemons default dispatch viewer placement to window on their own. Remove the Swift-side launch migration that writes `dispatch.viewer.placement: window` into the managed config, and its tests; if the app still needs to set it, use the daemon's `PUT /config/defaults {"dispatch_viewer":{"placement":"window"}}` instead of editing YAML.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-08)
Inbox: 20261108T005707514436Z-893ef814#1
Done: c2be26f86
Verified: not visually verified — launch-time removal with no UI; a debug launch would touch the owner's real ~/.leo config; fixture-driven test covers it

## B-365 · some menu items still reference Ghostty   [done]
Issue: #340
Type: bug
Report: some menu items still reference Ghostty
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-08)
Inbox: 20261108T012907592548Z-04c8f9f1#1
Attachments: .autopilot/bugs/B-365/leo-paste-20261108-012858-715.png
Done: f4ae9a545
Verified: screen capture, not attached — /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-365-2.png, -3.png (menus open, Leo titles); LeoAppMenuTests red→green

## B-366 · buttons in the about window link to ghostty repo and docs instead of…   [done]
Issue: #341
Type: bug
Report: buttons in the about window link to ghostty repo and docs instead of leo/leoterm
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-08)
Inbox: 20261108T012952605012Z-96d7a589#1
Done: 3d87c55b0
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-366-1.png (re-verify: AboutView unchanged since; full suite 4210 green)

## B-367 · Sometimes when you message the agent in the chat, it doesn't respond…   [done]
Issue: #342
Type: bug
Report: Sometimes when you message the agent in the chat, it doesn't respond in the chat, which is fine on desktop, but on iOS that means I don't see it unless I peek into what the terminal looks like. When a message is sent in chat (desktop app or iOS), make sure it gets replied to in chat if necessary. I don't know if there are any situations where we'd want to break that rule. If this is a change that needs to go into the daemon, message the leo agent to make the change.
Update (2026-11-14): accept your recommendation (merge it, then reply "B-367: done" so a run checks a chat reply end to end)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-08)
Inbox: 20261108T173642828275Z-d4a6f986#1
Attachments: .autopilot/bugs/B-367/Voice_note.m4a
Update (2026-11-08): leo agent reports the root cause is in the daemon (hooks from agents without the bridge mod dropped by the session gate after /clear) and fixed in blackpaw-studio/leo PR #327 (CI green); no app change needed.
Question: couldn't reproduce — isolated leo 0.82.2 (includes #327) with an unbridged autopilot-scratch: chat message via POST /api/v1/chat/<agent>/messages, simulated /clear, second message; both replies reached chat history and the daemon logged "chat: capture … posted" twice; the app only reads the chat history route, so no app change. Hooks/transcript were simulated (no real Claude turn). Evidence: /private/tmp/claude-501/leoe2e367/. Reply "B-367: close" to close it, or "B-367: <more detail>" to retry. Work kept on autopilot-shelved/B-367.
Answer: close
Done: closed — not reproducible (owner)

## B-376 · agent browser can't load hyatt.com (every page blank with an empty…   [done]
Issue: #349
Type: bug
Report: agent browser can't load hyatt.com (every page blank with an empty title; example.com loads fine). Kasada bot-check ips.js errors in a loop. Unverified hypotheses, test one at a time against hyatt.com: (1) the page-world console hook at LeoWKBrowserPage.swift:79 (LeoBrowserScripts.console at .atDocumentStart in .page) replaces console methods with non-native wrappers and exposes webkit.messageHandlers.leoConsole to the page; move it to the LeoAgent world without a page-visible handler, or install it only when browser_console is used. (2) The default WKWebView UA lacks the 'Version/x Safari/605.1.15' suffix; set configuration.applicationNameForUserAgent to match the installed Safari. If both fail, record it as a known WKWebView limitation, where the fix is handing the tab to the user. Reported by agent family; repro details on request.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-09)
Inbox: 20261109T210810161402Z-9b4a683b#1
Done: b7ce634f9, e8fde9370
Verified: not visually verified — no UI change; offscreen WKWebView probe loads hyatt.com with the fixed hook and is blank with the old one

## B-369 · i should be able to view the chat of a stopped agent without the start…   [done]
Issue: #345
Type: bug
Report: i should be able to view the chat of a stopped agent without the start agent question modal blocking the whole screen
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-08)
Inbox: 20261109T020523131001Z-a7853633#1
Done: 168f074d3, aa255f832
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-369-1.png

## B-370 · verify.md launch line's -ApplePersistenceIgnoreState YES shows a Configuration Errors dialog   [idea]
Note: the debug app parses the flag as Ghostty config and opens a "Configuration Errors" dialog during verify; fix the launch line in verify.md — verify infrastructure, not a product bug
Source: autopilot polish (B-365)

## B-372 · Toolbar pill reads "Idle" for a stopped agent   [idea]
Note: B-369 verifier observation, unconfirmed whether it predates B-369 — P2 never invent a state the daemon didn't report
Source: autopilot polish (B-369)

## B-373 · the update button on macos overflows now. not good. [Image #4] (Image…   [done]
Issue: #346
Type: bug
Report: the update button on macos overflows now. not good. [Image #4] [Image #5]
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-09)
Inbox: 20261109T135506634887Z-bb368b80#1
Attachments: .autopilot/bugs/B-373/leo-paste-20261109-135455-137.png, .autopilot/bugs/B-373/leo-paste-20261109-135457-164.png
Question: couldn't reproduce — the reproducing test never failed. Reading the screenshots as .leoUpdate folding into the toolbar overflow chevron, it asserted toolbar.visibleItems contains .leoUpdate with the real UpdatePill in a titled window with sidebar split and title/subtitle, sweeping widths 800–1700 pt, Chat beside the terminal and not, short and ~75-char pill states: 92/92 passed. The harness lacks the real LeoActivityCapsule, reset-zoom item, sidebar toggle/traffic lights and real macOS 26 chrome. Unconfirmed lead: with Chat beside the terminal, sideBySideFarSideReserve (56) may leave too little room for the pill and trailing groups; needs a GUI check in the debug app with a forced update state. Non-reproducing test diff kept at /private/tmp/claude-501/-Users-evan--leo-agents-leoterm--git-autopilot-lanes-B-373/80c932e0-43bd-49d9-931f-6aff9cf6ad63/scratchpad/b373-nonrepro-test.diff. Reply "B-373: close", or "B-373: <more detail>" (window width, pill text, Chat beside the terminal or not) to retry. Work kept on autopilot-shelved/B-373.
Answer: close
Done: closed — not reproducible (owner)

## B-374 · when i switch to an agent thats stopped to view the chat, it auto…   [done]
Issue: #347
Type: bug
Report: when i switch to an agent thats stopped to view the chat, it auto switches back to the last agent
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-09)
Inbox: 20261109T140334166280Z-ab1265a0#1
Question: couldn't reproduce — the implementer traced every path that writes the sidebar selection after a click on a stopped row and found none that snaps it back. The click path (rowClicked → selectAgentRow, then chatRequested → showChat) is correct; the only other writer is receiveAttachLinks → selectFocusedRow (Sidebar/LeoSidebarModel+AttachLinks.swift:109, the B-006 follow-focus rule). Best guess, unconfirmed: the previous agent's terminal stays in the window beside or under the chat, and a late focus report on it moves the selection back. Not tried: a GUI repro (host load was over 40) or focus tracing. Useful detail: window width, whether the previous agent was running with its terminal showing, click vs ⌃⇥/⌘N. Reply "B-374: close" to close it, "B-374: <more detail>" to retry, or "B-374: trace" to allow a debug-only focus/selection trace. Work kept on autopilot-shelved/B-374.
Answer: close
Done: closed — not reproducible (owner)

## B-377 · browser_eval (LeoWKBrowserPage.swift:180) runs its input as a function…   [done]
Issue: #350
Type: bug
Report: browser_eval (LeoWKBrowserPage.swift:180) runs its input as a function body, so a bare expression like `1+1` returns "null", although the tool description says "expression or statements". Auto-return a single expression, or fix the description. Reported by agent family.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-09)
Inbox: 20261109T210810339036Z-880b9051#1
Done: 7119ca3dd, 025024ab5
Verified: not visually verified — no UI change (browser_eval's result is an agent tool result)

## B-368 · theProbeSurvivesTheSidebarResizingAfterItReported is flaky   [done]
Issue: #344
Type: bug
Report: theProbeSurvivesTheSidebarResizingAfterItReported is flaky — red intermittently (3 of 3 fails on pre-B-358 commit 0cbbd83a7, green on a 4th full run), so a red CI run costs a re-run
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-358)
Done: f2c68564b
Verified: not visually verified — no UI change (test-only diff)

## B-375 · the task dismiss buttons in the popover from the toolbar dont work   [done]
Issue: #348
Type: bug
Report: the task dismiss buttons in the popover from the toolbar dont work
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-09)
Inbox: 20261109T193908985898Z-13120181#1
Question: couldn't reproduce — a test sending dismissTask(host:.local, agent:"alpha", id:"build") through a stub daemon passed, and the dismiss path (popover button → LeoAgentActions.dismissTask → DELETE /agents/{name}/tasks/{id}) reads correct. Unconfirmed suspects: (1) the toolbar popover is never key, so the Dismiss link may swallow the first click; (2) the daemon returns 409 for source:auto tasks and dismissTask silently swallows 409/404. Which tasks show a dead Dismiss (auto vs agent-reported), does a second click work, and does the sidebar popover fail too? Reply "B-375: close" to close it, or "B-375: <more detail>" to retry. Work kept on autopilot-shelved/B-375.
Answer: close
Done: closed — not reproducible (owner)

## B-378 · closingTheWindowFreesItsHiddenShells is flaky — failed in the…   [done]
Issue: #352
Type: bug
Report: closingTheWindowFreesItsHiddenShells is flaky — failed in the leo-v0.33.0 release CI (LeoTerminalRowsIntegrationTests.swift:1414, `await eventually { alive.view == nil }`), alongside B-368's theProbeSurvivesTheSidebarResizingAfterItReported; release CI tolerates zero failures, so either flake blocks a release
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-09)
Inbox: 20261110T003419242728Z-16554697#1
Done: e0daf5ecb
Verified: not visually verified — no UI change (object lifetime of a window-less surface)

## B-379 · cancellationClosesConnection is flaky — failed the leo-v0.33.1 release…   [done]
Issue: #353
Type: bug
Report: cancellationClosesConnection is flaky — failed the leo-v0.33.1 release CI (LeoUnixSocketTransportTests.swift:64, peerObservedClose.wait(timeout: .now() + 1) timed out); a 1s wall-clock wait on a hosted runner; release CI tolerates zero failures
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-09)
Inbox: 20261110T005836546016Z-6e140707#1
Done: 2f6080e9d
Verified: not visually verified — no UI change (test-only diff)

## B-380 · did you change behavior so that only the selected agent's status icon…   [dropped]
Issue: #354
Type: bug
Report: did you change behavior so that only the selected agent's status icon spins? if so i dont think its working. i have one agent spinning but the others dont spin when selected, just the one that spins just keeps spinning
Update (2026-11-14): drop it
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-09)
Inbox: 20261110T012831517385Z-204ed034#1
Question: couldn't reproduce — B-381 (landed 6aac92cfb) made every working agent's arrows turn regardless of selection or task, and its verifier saw the non-selected working rows keep turning (shots B-381-16 to B-381-19). A selected working row wasn't tested, because that would attach a real agent. I'd close this unless you still see it after merging autopilot. Reply "B-380: close" to close it, or "B-380: <more detail>" to retry.
Answer: drop it
Dropped: 2026-11-14 — owner answer: "drop it"

## B-381 · Working arrows always spin; static determinate pie; hide indeterminate…   [done]
Issue: #355
Note: Working arrows always spin; static determinate pie; hide indeterminate tasks
Why: The left status column should mean the same thing on every row; a still "rotate" glyph reads as stalled (Evan, 2026-11-09; mockup option B at https://claude.ai/artifact/JpaVq6SzSXzKPfoyUyiTgn).
Accept: A working agent's left arrows rotate whether or not it has a running task (reduce-motion still respected); a determinate task shows a static pie that steps with progress, no animation; an indeterminate running task shows no trailing indicator; a stalled task still shows its static stalled mark; the task stays reachable from the row (e.g. second-line task title opens it).
Out: iOS; new symbols; changes to task semantics in the daemon.
Source: owner (/feature, 2026-11-09)
Inbox: 20261110T014539393786Z-e99d4b80#1
Done: 87e56dcee, 0654c9b32
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-381-1.png

## B-385 · Agent browser blocked by Chase as an unsupported browser — the sign-in…   [done]
Issue: #357
Type: bug
Report: Agent browser blocked by Chase as an unsupported browser — the sign-in from chase.com/travel redirects to chase.com/digital/resources/privacy-security/security/system-requirements (requires Safari 17+). navigator.userAgent is "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko)" with no "Version/x Safari/605.1.15" suffix. Likely fix: set WKWebView applicationNameForUserAgent to "Version/<installed Safari major.minor> Safari/605.1.15". Reported by the family agent; Evan hit it 2026-11-10.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-10)
Inbox: 20261110T144926266729Z-02f08780#1
Done: 181560144 (4245 tests; 1 known flake). UA gains "Version/<installed Safari> Safari/605.1.15". Standalone WKWebView shows the suffix; hyatt.com and chase.com/travel load. Chase sign-in not reproduced end to end. Decisions D-756..D-758.
Verified: not visually verified — debug-app Open Browser failed with a daemon-connection error (outside the diff); checked in a standalone WKWebView instead

## B-387 · Land bundled leo daemon bump to 0.81.0 (PR #356)   [done]
Issue: #358
Why: Owner wants daemon bump PRs handled by autopilot instead of by hand (2026-11-10).
Accept: The lane merges PR #356's head commit 57d20ed2539c5fe0b3891c14deeb9ac55d3b7960 (git fetch origin bump/leo-0.81.0) unchanged, so shipping autopilot marks the PR merged; macos/Bundled/LEO_VERSION reads 0.81.0; the macOS app builds and the debug instance launches its bundled daemon at 0.81.0. Supersedes PRs #343, #337, #336.
Out: Closing or merging PRs on GitHub; any code change beyond the bump.
Source: owner (/feature, 2026-11-10)
Inbox: 20261110T145255549244Z-52a04e03#1
Done: 57d20ed25 (PR #356 head, merged --no-ff in c4952d79b; 4241 tests, lint clean). LEO_VERSION 0.81.0; v0.81.0 tarball sha256 matches and reports leo 0.81.0. Gap: the Debug app has no bundled helper, so "debug instance launches 0.81.0" was not demonstrated. Decisions D-749..D-750.
Verified: not visually verified — diff is only LEO_VERSION; Debug builds carry no bundled daemon

## B-389 · Bundled-leo bump workflow closes the bump PRs it supersedes   [done]
Issue: #360
Why: Old bump PRs pile up open (#343, #337, #336 behind #356); autopilot can't close PRs, so the workflow that opens them should (Evan, 2026-11-10).
Accept: When the auto-bump workflow opens a bump/leo-<version> PR, it closes every other open PR whose head branch starts with bump/leo- and whose version is lower, with a comment "Superseded by #<new>", and deletes nothing else; a PR with a higher version, or a non-bump PR, is never touched; the closing logic is a small script with tests for version ordering (0.9.0 < 0.10.0) and the no-other-PRs case. Workflow file change only plus that script; verified by a dry run of the script against fixture PR lists, not by running the workflow.
Out: Running or triggering the workflow; closing the current PRs by hand; changes to the leo repo's release side.
Source: owner (/feature, 2026-11-10)
Inbox: 20261110T145617481024Z-cbf0a989#1
Done: 689c966a9 (script tests pass; stubbed-gh dry run closed only the lower-version bump PR). CI only. Decisions D-751..D-755.
Verified: not visually verified — CI-only change, no UI

## B-386 · Agents can override the agent browser's user agent per tab   [done]
Issue: #359
Why: Some sites gate on the UA; agents should be able to choose it when the default doesn't work (Evan, 2026-11-10). Builds on the Chase default-UA fix.
Accept: An agent can set a custom user-agent string for a browser tab (on browser_tab_new and on an existing tab) and clear it to return to the default; the override applies to the next navigation and to page JS (navigator.userAgent); it lasts for the tab's lifetime only; the default stays the Safari-accurate UA from the Chase fix; the tool description says what the parameter does.
Out: iOS; overriding other fingerprint signals (locale, timezone, viewport); persisting overrides across app restarts.
Source: owner (/feature, 2026-11-10)
Inbox: 20261110T145137764251Z-b5f85f6c#1
Done: 3010fcffe 5967f05c0 (4251 tests, lint clean). New `browser_user_agent` tool and optional `user_agent` on `browser_tab_new`; empty clears; printable ASCII ≤1024; popups inherit. Decisions D-759..D-765.
Verified: not visually verified — the override is set only by an agent tool call; header-level tests cover it

## B-390 · i dont like that the status text subtitle on the sidebar rows taps to…   [done]
Issue: #361
Type: bug
Report: i dont like that the status text subtitle on the sidebar rows taps to the tasks popover, i keep clicking it by accident. maybe move that to a click on the spinning icon?
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-10)
Inbox: 20261110T173410332193Z-448cb462#1
Done: ad8b2707b (4251 tests, lint clean). Tasks popover opens from the row's leading state symbol; line-2 text is plain and a click selects the row. Mac only. Decisions D-766..D-771.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-390-6.png

## B-391 · Agent browser bridge hangs for good after an async browser_eval whose…   [done]
Issue: #362
Type: bug
Report: Agent browser bridge hangs for good after an async browser_eval whose page navigates mid-eval — family agent on secure.chase.com Chase Travel (2026-11-10 13:13 ET): the eval clicked a destination and "Search stays" (an SPA route change to hotel results), then awaited setTimeout(8000); the eval timed out at 30s, and from then on EVERY browser call (browser_tabs, browser_wait, a trivial eval, on any tab) times out at 30s. Suspect: the callAsyncJavaScript promise never settles after the navigation and blocks the bridge's serial queue; a timed-out call should release the queue and later calls should still answer. Leo 0.35.0.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-10)
Inbox: 20261110T181628366882Z-9e94299c#1
Done: d6a262e60 a63fc7305 (4253 Mac tests + LeoKit, lint clean). The daemon's 30 s cancel now frees the browser call queue and ends the page script at once; later calls answer in ≤55 ms (local-page repro). Mac only. Decisions D-772..D-775.
Verified: not visually verified — queue/cancellation logic, no UI change

## B-392 · Clearer error than WebKit's "no longer reachable" for a hung browser_eval   [idea]
Note: Agents get WebKit's opaque "Completion handler for function call is no longer reachable" js_error (~15 s) for a hung eval over HTTP; a clearer error would let the agent recover (VISION 4).
Source: autopilot polish (B-391)

## B-393 · an agent with running tasks shouldnt show as finished in the sidebar   [done]
Issue: #367
Type: bug
Report: an agent with running tasks shouldnt show as finished in the sidebar
Update (2026-11-14): yes — contract sent to the leo agent 2026-11-14; close once the bundled leo includes the pending.tasks hold
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-14)
Inbox: 20261113T000249679434Z-b97787b4#1
Question: couldn't reproduce on bundled leo 0.82.4 — isolated daemon with autopilot-scratch: 0.82.3 reports finished after turn.complete with pending.tasks=1 (red); 0.82.4 holds working with outstanding.tasks=1 across polls, a later turn.start clears it, clean and wakeups-only turn.complete give finished. A LeoKit test replaying the 0.82.4 payloads badges Working through the hold (passed first run, not committed). Evidence: /private/tmp/claude-501/b393-evidence/. Reply "B-393: close" to close it, or "B-393: <more detail>" to retry. Work kept on autopilot-shelved/B-393-2.
Answer: close
Done: closed — not reproducible (owner)

## B-394 · Agent toolbar Browser badge — count of tabs the agent opened since you…   [idea]
Note: Agent toolbar Browser badge — count of tabs the agent opened since you last viewed its browser (needs tab origin field, popup origin inheritance, per-agent seen counter; NSItemBadge is macOS 26+)
Source: owner (/idea, 2026-11-14)
Inbox: 20261113T002100795664Z-1fda9ff0#1

## B-395 · Agent move in Leo.app gives no feedback. (1) A refused move shows…   [done]
Issue: #368
Type: bug
Report: Agent move in Leo.app gives no feedback. (1) A refused move shows nothing: moving autopilot-scratch laptop→dionysus failed with daemon error "move refused: workspace_in_use: /Users/evan/.leo/agents/autopilot-scratch is the workspace of rowheight-scratch on Dionysus.local" and the app showed no error at all. Surface the daemon's refusal reasons (preflight list) in an alert/sheet. (2) A working move shows no progress, so you can't tell if it's doing anything. The CLI already streams phases (validate, preflight, idle-check, stop, pre-send, rsync-workspace, rsync-sessions, rsync-staging, commit, mark) then a summary; the app should show the same phases as progress (e.g. sheet or row status) and a completion state. Mac; check iOS move UI for the same gap.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-14)
Inbox: 20261114T191117906141Z-f0a8c025#1
Done: 9c86be822
Verified: not visually verified — only a screen capture (B-395-1.png); running-move stage text and multi-reason refusal covered by tests, not shown live (fixture daemon)
Reviewed: accepted 2026-11-14 — 282c2c9d1318

## B-396 · iOS move progress shows the daemon's move stages   [idea]
Note: VISION 3 (local = remote): B-395 shows daemon move stages on the Mac row; iOS move progress cover shows none. LeoKit onStage already exists.
Source: autopilot polish (B-395)

## B-397 · settings in Leo menu should open Leo settings window, not ghostty…   [done]
Issue: #370
Type: bug
Report: settings in Leo menu should open Leo settings window, not ghostty settings file (move that to a different menu item)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-14)
Inbox: 20261115T013159207133Z-cd96f64b#1
Done: 36cc25719 (merged in dde14dd4c; 4634 tests, lint clean). Leo ▸ Settings… (⌘,) opens the Leo settings window; Ghostty's config file moved to "Open Ghostty Config" (no shortcut). Decisions D-793..D-795.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-397-1.png

## B-399 · Land bundled leo daemon bump to 0.82.4 (PR #369)   [done]
Issue: #371
Why: Owner wants daemon bump PRs handled by autopilot instead of by hand (2026-11-10); 0.82.4 carries the B-393 pending.tasks working-state hold.
Accept: The lane merges PR #369's head commit 39bcb2fb8bcce17a235e60d6a85e4788b56a62ff (git fetch origin bump/leo-0.82.4) unchanged, so shipping autopilot marks the PR merged; macos/Bundled/LEO_VERSION reads 0.82.4; the macOS app builds and the bundled daemon tarball's sha256 matches and reports leo 0.82.4.
Out: Closing or merging PRs on GitHub; any code change beyond the bump.
Source: owner (/feature, 2026-11-14)
Inbox: 20261115T014752085869Z-2a6cfa2d#1
Done: 39bcb2fb8 (PR #369 head, merged unchanged via 3773cd608; landed in 56857fc1f; 4634 tests). LEO_VERSION 0.82.4; v0.82.4 tarball sha256 matches and reports leo 0.82.4.
Verified: not visually verified — diff is only LEO_VERSION; Debug builds carry no bundled daemon

## B-398 · Show/hide sidebar button in the top toolbar   [done]
Issue: #372
Why: the agents sidebar can be shown or hidden with one click from the window toolbar, not only from the Agents menu or ⌘⇧L (P1 every action is discoverable; Mac only, since iOS has no sidebar)
Accept: the toolbar has a standard sidebar toggle button (sidebar.left glyph) that sits at the leading edge next to the traffic lights and stays put when the sidebar collapses; clicking it hides and shows the sidebar using the same path as ⌘⇧L, keeping the remembered width and the existing no-squeeze guard (canToggleSidebar); the button's tooltip and accessibility label read "Hide Agents Sidebar" or "Show Agents Sidebar" to match the menu, and it is disabled whenever the menu item is; screenshots of both states in the default and hidden titlebar styles
Out: changes to the sidebar's contents or width behavior; toolbar customization; iOS
Source: owner (/feature, 2026-11-14)
Inbox: 20261115T014420705040Z-2fa283e5#1
Done: 5dc991b4d 7109883b5 (merged in 99a818f53). The toolbar's leading sidebar.left toggle is always present, hides/shows the sidebar via the ⌘⇧L path, and its tooltip/label/enabled state follow the menu through one helper. Gaps: hidden-titlebar shots look identical (agent windows ignore macos-titlebar-style); the disabled toggle looks as bright as enabled by eye (AX reports disabled). Decisions D-804..D-808.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-398-1.png

## B-401 · when you relaunch all the finished agents in the sidebar revert back…   [done]
Issue: #374
Type: bug
Report: when you relaunch all the finished agents in the sidebar revert back to idle state. is it possilble to pickup the same sidebar state when relaunching?
Update (2026-11-15): accept your recommendation (yes (same pattern as D-788))
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-15)
Inbox: 20261115T172307857844Z-207cea17#1
Question: Can't be fixed in the app: the daemon keeps attention in memory only, so after a daemon restart (e.g. restartIfUpdated on first launch after an update) every agent re-adopts as `unknown` and shows idle; a plain app relaunch already keeps `finished`. Send the leo agent the bug + contract (persist at-rest attention across restart: finished/needs_input/errored restored on adopt, working → unknown, keyed by name + attention token), build only LeoKit/Mac/iOS pin tests here, and close once a bundled leo has it? I'd pick yes (same pattern as D-788). Work kept on autopilot-shelved/B-401.
Answer: accept your recommendation (yes (same pattern as D-788))
Done: 339eb6d48 bf329b86f 039a03178 50805c6ce (daemon-restart repro + restore contract doc, LeoKit/Mac/iOS pins; contract sent to the leo agent 2026-11-15 19:23 EST). Daemon fix pending a leo release + bundled bump (D-815). Decisions D-816..D-820.
Verified: not visually verified — no UI change (docs and tests only; LeoKit 55/55, iOS FleetTests 15/15, Mac 4678/4678)
Reviewed: accepted 2026-11-15 — 31d028fbd013

## B-402 · Status tab header shows only model, effort and usage   [done]
Issue: #375
Why: The status tab's header button gets less cluttered, so the useful numbers can be read at a glance (P1).
Accept: The status plugin's tab header button no longer shows the context bar; it no longer shows cost; it still shows model, effort and usage; the status pane body is unchanged; screenshot of the debug build shows the new header
Out: Changes to the pane body; iOS (the bottom pane is Mac only); daemon or telemetry changes
Source: owner (/feature, 2026-11-15)
Inbox: 20261115T173431210598Z-bd9ebf13#1
Done: 9f9382c00 (merged in 6a730e9b2). Header reads `Opus 5.5 · high  77% · 5h 43%`: context bar and cost removed, body unchanged. Decisions D-813, D-814.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-402-1.png
Reviewed: accepted 2026-11-15 — 6a730e9b284d

## B-403 · Land bundled leo daemon bump to 0.84.0 (PR #376)   [done]
Issue: #377
Why: Owner wants daemon bump PRs handled by autopilot instead of by hand (2026-11-10); 0.84.0 carries the B-401 attention restore across daemon restart (leo #341).
Accept: The lane merges PR #376's head commit b28f6ea2ebbbdc41c444fe07834f4a041a9049d5 (git fetch origin bump/leo-0.84.0) unchanged, so shipping autopilot marks the PR merged; macos/Bundled/LEO_VERSION reads 0.84.0; the macOS app builds and the bundled daemon tarball's sha256 matches and reports leo 0.84.0.
Out: Closing or merging PRs on GitHub; any code change beyond the bump.
Source: owner (/feature, 2026-11-15)
Inbox: 20261116T012527351545Z-eaf50e5f#1
Done: b28f6ea2e (PR #376 head, merged unchanged via f6a960da1; landed in eb013d44f; 4678 tests). LEO_VERSION 0.84.0; v0.84.0 tarball sha256 matches and reports leo 0.84.0. Closes the daemon half of B-401. D-821.
Verified: not visually verified — diff is only LEO_VERSION; Debug builds carry no bundled daemon
Reviewed: accepted 2026-11-15 — eb013d44fa3c

## B-414 · Sidebar needs-you pill overlaps the edge row's text   [idea]
Note: The B-413 edge pill covers part of the row nearest the edge (e.g. "leave-fa…") — P1.
Source: autopilot polish (B-413)

## B-415 · Retake B-413 indicator shots with scratch-only rows   [dropped]
Note: B-413's top/bottom shots show real agents' names (badges zeroed; fixture can't hide rows); acceptance asked for scratch-only.
Source: autopilot polish (B-413)
Dropped: 2026-11-17 — screenshot chore, no product value

## B-416 · Download failure strip wraps to two lines   [dropped]
Note: B-404's failure strip wraps, so its height differs from the success strip — P2 visual consistency.
Source: autopilot polish (B-404)
Dropped: 2026-11-17 — cosmetic strip height

## B-417 · Download ending while the browser pane is closed shows nothing   [idea]
Note: A download that finishes or fails with the pane closed shows no strip; only `browser_downloads` has it — P2 failures shown plainly.
Source: autopilot polish (B-404)

## B-418 · Browser pane stays blank after a navigation becomes a download   [idea]
Note: Reads as nothing happening — P2.
Source: autopilot polish (B-404)

## B-419 · Browser address field shows a stale URL while focused   [done]
Issue: #391
Type: bug
Report: Address field shows a stale URL while focused (about:blank on pages one/two) — wrong text in the address bar, P1 Safari parity. Also seen in B-407 verify: the address bar shows the previous URL, one navigation behind.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-408)
Done: 521c151a4 e63df929f (merged in 075ad32a2; 5016 tests). Focused address bar follows the page until the user edits; Escape/blur restore, Return/tab change hand back. D-925..D-928.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-419-1.png
Reviewed: accepted 2026-11-17 — 075ad32a2081

## B-420 · ⌘L doesn't select the browser address field's text   [done]
Issue: #392
Type: bug
Report: ⌘L does not select the address field's text — P1 keyboard-first.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-408)
Done: c587cb529 (merged in 6db5b0ab9; 5018 tests). ⌘L and clicking into the unfocused bar select all its text. D-929..D-931.
Verified: not visually verified — auto-mode classifier denied the verifier's keystroke into the debug app; tests cover ⌘L and click select-all
Reviewed: accepted 2026-11-17 — 6db5b0ab9fb5

## B-421 · Open browser pane collapses ~15 s after autopilot-scratch stops   [done]
Issue: #393
Type: bug
Report: Open browser pane collapses within ~15 s when the agent is stopped — the pane vanishes under the user.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-408)
Done: 8979b86f9 1aa02dc52 3ea196aac (merged in 25ef6cb19; 5018 tests). A stopped agent's open browser pane stays; only a removed agent's closes; stop-cancelled calls say "The agent stopped". LeoKit, so iOS gets it too. D-932..D-933.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-421-2.png
Reviewed: accepted 2026-11-17 — 25ef6cb19052

## B-422 · Hosted iOS test host crashes on unimplemented PushCleanupClient.load   [done]
Issue: #394
Type: bug
Report: Hosted iOS test host crashes when launch `reconcile` calls the unimplemented `PushCleanupClient.load` test value during a test (1 of 4 runs; on main, not B-305) — flaky iOS test runs
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-305)
Done: 79271cf06 db3b550f2 (merged in dcd049de7; LeoKit 1900, LeoFeatures 501, iOS 125 + 61 UI tests). The hosted iOS test host no longer sends launch/scene-phase actions, so no unimplemented dependency runs; mutation check reproduces the crash. iOS only. D-934..D-936.
Verified: not visually verified — no UI change (test-host-only gate)
Reviewed: accepted 2026-11-17 — dcd049de7abb

## B-423 · iOS address bar keeps the previous URL after a rejected localhost navigation   [idea]
Note: keeps the field consistent with the page the user is looking at (P2)
Source: autopilot polish (B-305)

## B-424 · Device check: keyboard raised when the agent focuses a field hides the iOS pill   [idea]
Note: typing handoff clarity (P2); verified only in the simulator
Source: autopilot polish (B-305)

## B-425 · Daemon localhost proxy so iPhone pages can reach an agent machine's localhost   [idea]
Note: P3 local = remote; B-305 ships a plain localhost_unreachable explanation instead
Source: autopilot polish (B-305)

## B-426 · After Return on a new address, the bar shows the old page's URL until the new page commits   [done]
Issue: #395
Type: bug
Report: After Return on a new address, the bar shows the old page's URL until the new page commits (`LeoAgentBrowserPaneViewController.swift:162-164`); predates B-419. Safari keeps the typed address during load — Safari parity (P1).
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-419)
Done: 4e0c561ea a0cb2acc6 792fb4298 (merged in 2e7220332; 5027 tests, lint clean). The bar keeps the typed address while the new page loads; a failed, cancelled or unstartable load falls back to the page URL. Mac only. D-937..D-939.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-426-1.png
Reviewed: accepted 2026-11-17 — 2e7220332033

## B-427 · Takeover pill's "Give Back" click does nothing after a Return commit in the browser pane   [done]
Issue: #396
Type: bug
Report: Takeover pill's "Give Back" click does nothing after a Return commit in the browser pane — no effect in two verifier attempts (by coordinate and by element id); unconfirmed, possibly Peekaboo delivery; not caused by B-419 — P1 keyboard-first/Mac-native
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-419)
Question: couldn't reproduce — a toolbar test types an address, presses Return (window refusing to resign focus), then clicks Give Back with a real mouse down/up: control returns to the agent and the button hides; same without a Return commit. The unit harness has no real WKWebView, window activation or Peekaboo delivery, so a verifier click-delivery artefact fits the report; a native CGEvent click in the isolated debug app against autopilot-scratch would settle it. Reply "B-427: close" to close it, or "B-427: <more detail>" to retry. Work kept on autopilot-shelved/B-427.
Answer: close
Done: closed — not reproducible (owner)

## B-429 · Stopped agent's open browser pane doesn't say the agent stopped   [dropped]
Note: the pane stays calm but shows only the Idle pill, not why it's idle (P2)
Source: autopilot polish (B-421)
Dropped: 2026-11-17 — duplicate of B-372

## B-430 · Address field keeps its text selected after Return   [idea]
Note: the bar looks mid-edit after a navigation starts (P1 Safari parity)
Source: autopilot polish (B-426)

## B-431 · CI flake — Leo CI test-macos "Unit tests" hangs until the 900s…   [done]
Issue: #397
Type: bug
Report: CI flake — Leo CI test-macos "Unit tests" hangs until the 900s timeout; last test started was attachmentResponseDownloadsIntoWorkspace() in the browser downloads tests (likely the known WKWebView hang). Hit main 8d9248096 (run 44201642042) and the leo-v0.36.1 release run 44201644337 (passed on rerun). Fix at cause so it can't block releases.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-17)
Question: couldn't reproduce — LeoWKBrowserDownloadTests ran 25× in isolation on the lane build, all passing (~12 s, no hang). Full single-host-process suite runs (as CI, run-unit-tests.sh) hit their own 300–400 s timeout twice at different tests, never the download tests, with load 125–180, so they say little about CI. In run 44201642042's log the last tests logged were LeoWKBrowserPageTests, not attachmentResponseDownloadsIntoWorkspace, but the log is block-buffered; run 44201644337's failed attempt log is gone. Unproven suspects: unbounded evaluateJavaScript/takeSnapshot/pdf awaits in the WKWebView page tests, and LeoHTTPFixtureServer.stop() closing the listener while accept() blocks. Suggested retry scope: per-test time limits + unbuffered output in the unit-test script so a hang names its test, and deadlines on the WebKit awaits (Mac only). Reply "B-431: close" to close it, or "B-431: <more detail>" to retry. Work kept on autopilot-shelved/B-431.
Answer: close
Inbox: 20261118T020458680192Z-72eeed98#1
Done: closed — not reproducible (owner)

## B-432 · CI flake — Leo iOS CI "App tests":…   [done]
Issue: #398
Type: bug
Report: CI flake — Leo iOS CI "App tests": theAgentsTypingClicksAndPicksChangeThePageLikeAUsers() failed after 32.7s with 1 issue, alongside an RBSAssertionErrorDomain Code=2 "Specified target process … does not exist" log. Hit main 8d9248096 (run 44201641773); passed on 8d20e6250. Fix at cause so it can't keep main red.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-17)
Question: couldn't reproduce — LeoIOSBrowserTests alone (8/8) and the full LeoTests bundle (125/125) passed 3× on a warm iOS 26.5 simulator and 2× on a freshly erased one; the target test took ~4.1 s vs 32.7 s in CI. CI log (run 44201641773): it failed at its first await, host.openPage("form") (LeoIOSBrowserTests.swift:29), hitting LeoIOSBrowserPage.load's 28 s navigation deadline as the first WebKit user in the process ("WebContent process took 3.12 seconds to launch", "Failed to resolve host network app id … com.apple.WebKit.Networking"); the RBSAssertion lines are teardown noise. Likely a cold WebKit process start on the hosted simulator; a retry would need that run's leo-ios-xcresult artifact. Reply "B-432: close" to close it, or "B-432: <more detail>" to retry. Work kept on autopilot-shelved/B-432.
Answer: close
Inbox: 20261118T020458768349Z-88087e88#1
Done: closed — not reproducible (owner)

## B-218 · Remove remaining Ghostty branding from user-facing strings   [done]
Why: Shipped Leo still says "Quit Ghostty?" and "Update Ghostty and Restart"; Ghostty branding in a Leo app is immediately noticeable.
Accept: No "Ghostty" in any Leo dialog, menu, palette entry, About text or accessibility label; a grep of user-facing strings in macos/Sources/App and Features/Leo is clean; tests pass.
Out: Bundle IDs, the ghostty CLI name, internal identifiers, upstream-only code paths the user never sees, the Open Ghostty Config item (B-400).
Source: owner (/feature, 2026-11-17)
Inbox: 20261118T021310552058Z-d91db23d#61
Issue: #222
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Done: 6d81f197a 84fcfc5f1
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-218-1.png
Reviewed: accepted 2026-11-18 — 4be252b4fc79

## B-371 · Composer refuses messages to a stopped agent instead of swallowing them   [done]
Issue: #399
Why: Text typed to a stopped agent vanishes silently, which is a trust failure in the chat.
Accept: The composer for a stopped agent is disabled or says why; sending shows an explicit refusal; the stopped-chat path has a test.
Out: Starting the agent from the composer.
Source: owner (/feature, 2026-11-17)
Inbox: 20261118T021310552058Z-d91db23d#56
Note: seen by the B-369 verifier (pre-existing): with the stopped-agent chat now visible, the composer accepts text but nothing happens — P2 calm, honest state
Done: 86e6a05e4 17b5ef323
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-371-1.png
Reviewed: accepted 2026-11-18 — 4a8cda645f85

## B-388 · Fix the LeoTemplateListTests refetch flake under load   [done]
Issue: #400
Why: manualRefreshRefetchesEveryLoadedMachinesList fails on a loaded host (1 s awaitCondition default on a network-ordered refetch), producing noisy CI reruns.
Accept: The test passes in repeated runs at load average above 30; its assertions are unchanged; the wait is injected or given a longer bound, never a sleep.
Out: Other flaky tests.
Source: owner (/feature, 2026-11-17)
Inbox: 20261118T021310552058Z-d91db23d#51
Note: 1 s wait timeout fails under heavy host load; noisy CI re-runs.
Done: 0b7288ddb
Verified: not visually verified — test-support change only; full suite 5029 green
Reviewed: accepted 2026-11-18 — dd1f3def2b38

## B-384 · Toolbar task capsule stops spinning for indeterminate and stalled tasks   [done]
Issue: #401
Why: The toolbar capsule still spins for indeterminate tasks and beside Stalled…, against the calm direction set in B-381.
Accept: The toolbar capsule shows no spinner for indeterminate or stalled tasks; determinate tasks keep the static pie; a presentation test covers each case.
Out: Changing the done or failed styles.
Source: owner (/feature, 2026-11-17)
Inbox: 20261118T021310552058Z-d91db23d#46
Note: VISION 2 calm; seen in B-381-15.png
Done: 426e744ec
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-384-1.png
Reviewed: accepted 2026-11-18 — 3ca216725378

## B-383 · iOS task rows drop the spinner (B-381 parity)   [done]
Issue: #402
Why: iOS keeps the indeterminate spinner Evan removed on Mac in B-381, breaking Mac/iOS parity.
Accept: Indeterminate iOS task rows show no spinner; determinate rows show a static pie; a test covers both styles.
Out: Mac changes (done in B-381).
Source: owner (/feature, 2026-11-17)
Inbox: 20261118T021310552058Z-d91db23d#41
Note: Keeps iOS consistent with the Mac change in B-381 (repo Mac/iOS rule; iOS half deferred)
Done: c6d394aaa d661e76ff
Verified: not visually verified — no fixture for a live indeterminate task; iOS LeoTests 125 + LeoKit 1900 green
Reviewed: accepted 2026-11-18 — 82075531ae38

## B-382 · Show Tasks in the agent row's context menu   [done]
Issue: #403
Why: Show Tasks exists only as an accessibility action, so mouse users have no route to the Tasks popover from the row.
Accept: The agent row context menu has Show Tasks when a task exists; it opens the same popover as the accessibility action; a test covers the menu item's presence.
Out: Reworking the row's error line.
Source: owner (/feature, 2026-11-17)
Inbox: 20261118T021310552058Z-d91db23d#36
Note: When an error or env warning takes line 2, an indeterminate task has no mouse route to Tasks (only VoiceOver) — VISION 1
Done: 137053a69
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-382-0.png
Reviewed: accepted 2026-11-18 — c69660e66140

## B-351 · Agent move errors readable without hovering   [done]
Issue: #404
Why: A refused move's reason is unreadable at normal sidebar width unless you hover.
Accept: A move error shows in full at default sidebar width without hover, wrapping to at most two lines; the tooltip stays; a view test covers a long message.
Out: Rewording daemon error text (B-352).
Source: owner (/feature, 2026-11-17)
Inbox: 20261118T021310552058Z-d91db23d#31
Note: B-340 review: the sidebar row error is lineLimit(1) and truncates at normal width; full text only in the tooltip (Calm: a plain failure should be readable without hovering)
Done: 235b7835b
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-351-2.png
Reviewed: accepted 2026-11-18 — e5155196e25f

## B-428 · Drag-select part of the URL in an unfocused address bar   [done]
Issue: #405
Why: Safari lets you drag-select part of the URL; here the first drag can't, because an unfocused mouseDown selects all and swallows the drag.
Accept: Dragging in an unfocused address bar selects a partial range; a click without drag still selects all; a test covers both.
Out: Changing ⌘L behaviour (B-420).
Source: owner (/feature, 2026-11-17)
Inbox: 20261118T021310552058Z-d91db23d#26
Note: the first click selects everything and skips `super` (`LeoAgentBrowserToolbar.swift:303`); Safari lets that drag partially select — P1 Safari parity
Done: 2f41ff8a9
Verified: not visually verified — browser pane needs a scratch daemon with a stub claude; synthetic NSEvent tests, full suite 5042 green
Reviewed: accepted 2026-11-18 — 580e44c0788b

## B-335 · Set Environments and Switch menu parents disabled for a pending agent…   [done]
Issue: #406
Note: Set Environments and Switch menu parents disabled for a pending agent row
Why: The same AppKit submenu-parent quirk B-329 fixed for Set Template is still open for these two parents on a pending row.
Accept: Set Environments and Switch to are disabled for a pending row, matching Set Template; the parents carry an action the window validates; a unit test fails before the fix.
Out: Changing which environments are offered.
Source: owner (/feature, 2026-11-17)
Inbox: 20261118T021310552058Z-d91db23d#21
Note: Mac-native enable/disable — same AppKit submenu-parent-without-action quirk B-329 fixed for Set Template
Done: 7d9914654
Verified: not visually verified — a pending row needs spawned agents; xib action-binding test (red before fix) + pending-row enablement test, full suite 5045 green
Reviewed: accepted 2026-11-18 — fdb5bbdb665f

## B-182 · Clearing a restored custom terminal name brings back the live title   [done]
Why: After a restart, clearing a custom name brings back the stale saved title instead of the live one.
Accept: A renamed terminal restored after restart, then cleared, shows the live OSC title at once; a restored user name still displays; a test covers decode-then-clear.
Out: Changing the saved-state format.
Source: owner (/feature, 2026-11-17)
Inbox: 20261118T021310552058Z-d91db23d#16
Issue: #186
Note: parked (triage 2026-10-08) — triage 2026-10-07 — speculative polish; promote with /feature if wanted
Done: 96ec8d240
Verified: not visually verified — restart-restore needs a relaunch with saved state, which the isolated launch ignores; decode-then-clear test red before fix, full suite 5046 green
Reviewed: accepted 2026-11-18 — 58e41019f5bb

## B-400 · Gear icon on Settings…, not Open Ghostty Config   [done]
Issue: #407
Why: The gear sits on the Ghostty config item instead of Settings…, against the first-party convention.
Accept: The gear icon is on Settings…; Open Ghostty Config has no gear; a test or screenshot confirms both.
Out: Removing or renaming the Ghostty config item.
Source: owner (/feature, 2026-11-17)
Inbox: 20261118T021310552058Z-d91db23d#11
Note: B-397 moved Settings… to Leo settings; the gear stayed on "Open Ghostty Config" (AppDelegate.swift:1416). First-party Mac apps put the gear on Settings… (P1)
Done: 32fe5cb62
Verified: not visually verified — this host (macOS 27) renders no menu icons; LeoSettingsMenuIconTests + peekaboo menu list, full suite 5047 green
Reviewed: accepted 2026-11-18 — 9c9070a2f302

## B-299 · iOS Settings gets the Defaults, Delegation and Daemon panes   [done]
Issue: #408
Why: iPhone Settings lacks the Defaults, Delegation and Daemon panes, so the phone can't manage delegation or see daemon state (Mac/iOS parity).
Accept: iOS Settings lists Defaults, Delegation and Daemon panes; each reads and writes through the same LeoKit model the Mac uses; tests plus a simulator screenshot.
Out: Agent Appearance rules (B-319); draft persistence (B-300); prompt-file picker (B-301).
Source: owner (/feature, 2026-11-17)
Inbox: 20261118T021310552058Z-d91db23d#6
Note: iOS Settings: add the Defaults, Delegation and Daemon panes (deferred from the 2026-10-24 iOS Settings spec)
Inbox: 20261024T234538588365Z-c9abba09#1
Done: b8b247cc8 91009b306 a9a4226ab e70af7f08 8d04f4ae7 766a75cc1 afd5efabb 49f5844bf
Verified: screen capture — iOS simulator screens of Defaults, Daemon, Web UI, Hosts, Delegation (light/dark), /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-299-1.png … B-299-11.png
Reviewed: accepted 2026-11-18 — 995a7eb77497

## B-302 · iOS task prompt editor sits inside the safe area   [done]
Issue: #409
Why: The task prompt editor's bottom edge clips above the home indicator on every iPhone; the one fix attempt broke a UI test and was reverted.
Accept: On an iPhone simulator the prompt editor's bottom edge sits inside the safe area with no clipping; the UI test that broke last time passes; simulator screenshot inspected at native pixels.
Out: Other Settings panes; keyboard handling changes.
Source: owner (/feature, 2026-11-17)
Inbox: 20261118T021310552058Z-d91db23d#1
Note: iOS Settings: the task prompt editor's bottom edge clips above the home indicator (usesBottomSafeArea fix broke a UI test, reverted)
Inbox: 20261024T234539423483Z-b13bef15#1
Done: 2a7b603a4
Verified: screen capture — iOS simulator at native pixels, /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-302-1.png, B-302-2.png
Reviewed: accepted 2026-11-18 — 90615b86c62d

## B-437 · iOS task prompt editor side edges ignore the safe area in landscape   [done]
Issue: #410
Type: bug
Report: iOS task prompt editor side edges ignore the safe area in landscape — TaskPromptViewController.swift:63-64 pins leading/trailing to the view, so in iPhone landscape the text may sit under the notch or Dynamic Island (inferred from code, not run)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-302)
Done: c32801b6c (editor pinned to the side safe area; new landscape layout test failed before, passes after; LeoTests 126 pass). Decision D-993.
Verified: not visually verified — no isolated iOS launch recipe in verify.md; the layout test measures the real laid-out view
Reviewed: accepted 2026-11-24 — edf4408a04be

## B-433 · Ghostty.sdef AppleScript dictionary still says Ghostty   [idea]
Note: ~19 hits in Ghostty.sdef; Script Editor users see Ghostty branding — P1 first-party feel
Source: autopilot polish (B-218)

## B-434 · iOS composer still sends to a stopped agent (starts it, no Start bar)   [idea]
Note: decide whether iOS needs a Start bar before any refusal (Mac refuses since B-371) — P2 honest state, parity
Source: autopilot polish (B-371)

## B-435 · Task popover and header strip still spin for indeterminate tasks   [idea]
Note: LeoTaskDetailRow (LeoTaskListView.swift:40) still shows a ProgressView spinner for indeterminate tasks — P2 calm, same direction as B-381/B-384
Source: autopilot polish (B-384)

## B-436 · iOS Make Active preview is plain paragraphs with no emphasis on changed roles   [idea]
Note: clearer confirmation before switching delegation profile on iOS; also move the preview wording and effort-level list into LeoKit (duplicated on iOS)
Source: autopilot polish (B-299)

## B-441 · on mac when a chat message has multiple images, in the full screen…   [done]
Issue: #411
Type: bug
Report: on mac when a chat message has multiple images, in the full screen view i should be able to use the arrow keys or buttons to cycle through them
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-23)
Inbox: 20261124T005424260130Z-a6852666#1
Done: be1b94b97 ce0441d3e ec7c8a71b (←/→, header chevrons and View ▸ Previous/Next Image step a message's images in the full-window viewer; bare-arrow tests failed before the fix; Mac suite 5054 pass). Decisions D-997..D-1000.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-441-1.png
Reviewed: accepted 2026-11-24 — 45a6e33e9dc4

## B-443 · we need a way to change the branch/tag for a plugin without having to…   [done]
Issue: #415
Type: bug
Report: we need a way to change the branch/tag for a plugin without having to reinstall it
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-23)
Inbox: 20261124T014054218316Z-edf65908#1
Done: d5a444e50 2768f7b37 fc5a33d90 4fb9f0f72 (Settings ▸ Plugins: a git plugin row shows the ref it follows and Change… switches branch/tag via the updater and the approval sheet, no reinstall; LeoKit updater 16/16, Mac suite 5061 pass). Decisions D-1001..D-1007.
Verified: not visually verified — the published leo-plugin-usage tags need plugin API 2 and this build supports 1, so the Change… flow couldn't be driven; unit tests cover it
Reviewed: accepted 2026-11-24 — 0809800ef115

## B-440 · Drag a Browser or Files tab to dock it on the right or below   [done]
Issue: #412
Why: Follow-up to the right/below docking item: moving a pane by dragging is the natural direct-manipulation route on the Mac (P1).
Accept: Dragging a Browser or Files tab over the terminal shows a Dock Below or Dock Right drop zone only during the drag; dropping it docks the pane exactly as the menu command does (tested through the same code path); an Escape or a drop outside a zone leaves the layout unchanged; screenshot of the drop zone from the isolated debug build
Out: Dragging panes between windows; docking on the left or top; iOS
Source: owner (/feature, 2026-11-23)
Inbox: 20261124T005228052478Z-9065746d#1
Done: 8509119b7 10a0d4202 e1380172e (dragging a Browser or Files tab over the terminal shows a Dock Right/Below zone for the other edge only; a drop docks through the same LeoPaneDockController.move as the menu; a drop outside slides back; suite 5143 pass). Decisions D-1029..D-1033.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-440-6-zone.png
Reviewed: accepted 2026-11-24 — 96e9bfa7f0e0

## B-439 · Dock the Browser and Files panes on the right or below the terminal   [done]
Issue: #413
Why: You can see the agent's page below the terminal while you read its code on the right (P4: everything through Leo; P1: keyboard-first). This is option B from Evan's pick on 2026-11-23; mockup: /Users/evan/.leo/agents/leoterm/scratchpad/pane-orientation-mockups/option-b-dock-per-pane.png (HTML next to it).
Accept: Browser and Files each dock either on the right or below the terminal, set per pane and the same for every agent, and each pane's position survives a relaunch (tested); you can move a pane from View ▸ Dock Focused Pane Right/Below (⌃⌥⌘→ / ⌃⌥⌘↓, checked for conflicts with existing Leo and macOS shortcuts) and from its tab's right-click menu; panes on different edges are both visible at once, and panes on the same edge are tabs as they are today; each dock has its own divider and remembered size, a drag stops at a 200 pt minimum instead of collapsing, and closing a docked pane gives its space back to the terminal (tested); the agent drawer stays under the terminal column; screenshots from the isolated debug build of both panes on the right, browser below with files on the right, and after a relaunch
Out: Drag-to-dock (a separate follow-up item); positions that differ per agent; docking on the left or top; iOS (Mac only, since the panes exist only on Mac)
Source: owner (/feature, 2026-11-23)
Inbox: 20261124T005227812070Z-030f6ea1#1
Done: 556b22129 e8be92072 a3da0003e dfba6b0d0 73f35b630 81235c153 (Browser and Files each dock right or below, app-wide, kept across relaunch; View ▸ Dock Focused Pane Right/Below ⌃⌥⌘→/⌃⌥⌘↓ and tab right-click menu; 200 pt dock minimum; full suite 5126 pass; 1 fix round + 1 re-verify). Decisions D-1015..D-1023.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-439-1.png
Reviewed: accepted 2026-11-24 — cca402d84635

## B-438 · Reorder sidebar sections, including plugin sections   [done]
Issue: #414
Why: You can drag the sidebar's sections into the order you want, and that order stays after a relaunch. This covers built-in sections like Agents and Terminals as well as sections that plugins add, such as Usage (P6: the sidebar is the navigation).
Accept: Dragging a section header moves the whole section, and the new order survives a relaunch (tested); each section header's right-click menu has Move Up and Move Down, so you can reorder without dragging (P1); a newly installed plugin's section appears at the bottom, and removing a plugin drops its section without disturbing the order of the others (tested); screenshots from the isolated debug build, before and after moving a plugin section above Agents
Out: No reordering of rows inside a section, no hiding or collapsing sections, no sync of the order across Macs, and no iOS (Mac only: the sidebar sections and plugins exist only on Mac)
Source: owner (/feature, 2026-11-23)
Inbox: 20261123T235734756623Z-26910159#1
Done: 528d8629f 701976cbc b861fd455 c1121bfc8 ae0dd9219 ffdb37a24 ebbdec925 (sidebar sections reorder by header drag or Move Up/Down, order app-wide and kept across relaunch; new plugin sections land at the bottom; full suite 5091 pass; 1 fix round). Decisions D-1008..D-1014.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-438-12.png
Reviewed: accepted 2026-11-24 — d9842679a19a

## B-442 · Mac composer on a moved agent still offers Start and shows Idle   [done]
Issue: #416
Type: bug
Report: Mac composer on a moved agent still offers Start and shows Idle — the composer says "Start <name> to send a message" and the header pill reads "Idle" on a moved agent; VISION 2 (never invent a state the daemon didn't report); the B-324 plan named LeoChatSendGate as the follow-up
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-324)
Done: ee6f67417 (a moved agent's header pill reads "Moved to <host>" and the composer refuses send naming the host, no Start or Idle; Mac only; suite 5129 pass). Decisions D-1024..D-1027.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-442-1.png
Reviewed: accepted 2026-11-24 — 55d23af2799e

## B-444 · Escape doesn't close the full-window image viewer while caps lock is on   [done]
Issue: #417
Type: bug
Report: Escape doesn't close the full-window image viewer while caps lock is on — Escape closes the viewer on a plain press, so with caps lock on the key looks dead (principle 1)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-441)
Done: 4683730be (Escape closes the full-window viewer with caps lock on; a real chord on Escape still doesn't; failing test first; suite 5131 pass). Decision D-1028.
Verified: not visually verified — reproducing needs an image in a chat on the isolated debug app plus a synthetic caps-lock key event, and verify.md has no recipe for either; a test reproduces it
Reviewed: accepted 2026-11-24 — 315518028f82

## B-445 · Right-click on a chat image misses after a send (reply shifts scroll)   [done]
Issue: #418
Type: bug
Report: Right-click on a chat image misses after a send (reply shifts scroll) — the chat reply shifts the scroll position, so the context menu hits the wrong target (verifier saw it)
Update (2026-11-25): accept your recommendation (close)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-441)
Question: couldn't reproduce — the implementer traced send → LeoChatScrollPin (re-pins only within 40 pt of the bottom; tests cover it) → the image right-click (LeoChatAttachmentDragView.hitTest passes right-clicks to the SwiftUI .contextMenu, independent of scroll) and found no app defect; likely the B-441 verifier clicked stale screenshot coordinates after the stub reply scrolled. Reply "B-445: close" to close it, or "B-445: <more detail>" to retry. I'd pick close. Work kept on autopilot-shelved/B-445.
Answer: accept your recommendation (close)
Done: closed — not reproducible (owner accepted the close pick, 2026-11-25)

## B-447 · Flaky focus-landing tests in LeoRowSplitIntoShellTests   [done]
Issue: #420
Type: bug
Report: Flaky focus-landing tests in LeoRowSplitIntoShellTests — aRowKeepsItsSplitLayoutAcrossASwitch and closingTheShownRowsPaneHandsTheRowToTheNextFocusedPane time out intermittently (seen during B-438's full suite; file untouched by B-438); P6
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-438)
Done: aa2582d32 e961c85ca (landed 79ec7ee26; Ghostty.FocusMover: an older focus move's retry never takes focus back from a newer one; deterministic red test FocusMoveOrderTests). Mac only. D-1037..D-1041.
Verified: not visually verified — GUI session captured blank; 79 targeted tests + 3 repeats green
Reviewed: accepted 2026-11-27 — 79ec7ee26583

## B-453 · Composer placeholder says Start on a restoring agent   [done]
Issue: #421
Type: bug
Report: Composer placeholder says Start on a restoring agent — on a non-moved agent in `.restoring` the placeholder still reads "Start <name> to send a message" while the send refusal says to wait until it's running (LeoChatPane.swift:272); VISION 2, never invent a state the daemon didn't report
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-442)
Done: ddf9e0d49 (landed b18726f6e; placeholder + send tooltip say "<name> is still starting" while restoring). Mac only. D-1035, D-1036.
Verified: not visually verified — an agent can't be put into .restoring in the isolated debug app without touching real agents; unit test covers the strings
Reviewed: accepted 2026-11-27 — b18726f6e340

## B-454 · Escape doesn't dismiss the progress overlay while caps lock is on   [done]
Issue: #422
Type: bug
Report: Escape doesn't dismiss the progress overlay while caps lock is on — macos/Sources/Features/Leo/Progress/LeoEscapeDismiss.swift:28 uses the same `isDisjoint(with: .deviceIndependentFlagsMask)` check B-444 fixed in the image viewer (principle 1)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-444)
Done: 9fa7210c0 (landed a3738d88a; shared NSEvent.ModifierFlags.isChordFree used by the progress Escape monitor and the chat image viewer). Mac only.
Verified: not visually verified — caps lock can't be driven through the GUI tooling; tests send real NSEvent keyDowns through NSApp.sendEvent
Reviewed: accepted 2026-11-27 — a3738d88a7f4

## B-446 · Menu items for the chat image viewer's Open/Exit Full Window and Close   [idea]
Note: principle 1: every action has a menu item
Source: autopilot polish (B-441)

## B-448 · A plugin section moved to the top reads as part of Agents   [idea]
Note: a plugin section moved to the top sits above the fixed "Agents" title and search field, so it reads as if it belongs under Agents — P6
Source: autopilot polish (B-438)

## B-449 · After a relaunch the Files pane starts closed and the right dock is empty   [idea]
Note: after a relaunch Files starts closed for that row, so the right dock is empty until it's toggled — P6: the window should come back as it was
Source: autopilot polish (B-439)

## B-450 · Opening a second file can squeeze the terminal and hide the sidebar   [idea]
Note: opening a second file once squeezed the terminal to ~380 pt and auto-hid the sidebar (seen once during B-439's first verify) — P6: the content area shouldn't shift under you
Source: autopilot polish (B-439)

## B-451 · Outline comes back ~20 pt narrower after a window zoom or tile jump   [idea]
Note: the widening-back restore after a zoom or tile jump gives width back only to the editor — P1: layout should return to where it was
Source: autopilot polish (B-439)

## B-452 · iOS may show Idle for a moved agent too   [idea]
Note: check ChatThreadTitleView.swift:80 and AgentPresentation.swift:17 for the Idle-on-moved case B-442 fixed on Mac; file a bug if iOS can show a moved agent — Mac/iOS parity
Source: autopilot polish (B-442)

## B-455 · Escape doesn't dismiss the agent-browser handoff banner with caps lock on   [idea]
Note: macos/Sources/Features/Leo/AgentBrowser/UI/LeoHandoffBanner.swift:180 uses the same `isDisjoint(with: .deviceIndependentFlagsMask)` check B-444 fixed (principle 1); a bug past the 3-bug cap
Source: autopilot bug (B-444)

## B-456 · Inbox "Finished since you looked" shows sentinel previews like…   [done]
Issue: #428
Type: bug
Report: Inbox "Finished since you looked" shows sentinel previews like "NO_REPLY" (seen live 2026-11-24 for agent trader on leo v0.87.0). Filter sentinel/empty turn previews (NO_REPLY and similar) on Mac and iOS: fall back to a neutral "Finished" line. Logic belongs in LeoKit (LeoInbox derivation).
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-25)
Inbox: 20261125T014930386649Z-415a1a06#1
Attachments: .autopilot/bugs/B-456/05-scratch-selected.png
Done: 59184dcea e76c3dc17 (landed e80427b9d; LeoInbox drops sentinel/empty previews, both apps show "Finished"). Mac + iOS via LeoKit. D-1042, D-1043.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-456-2.png
Reviewed: accepted 2026-11-27 — e80427b9d483

## B-457 · Inbox stale open questions: live data on 2026-11-24 surfaced…   [idea]
Note: Inbox stale open questions: live data on 2026-11-24 surfaced unanswered leo_chat_asks 35d (leoterm), 14d (mountain-town), 22h (subway-sim) old. Add a way to handle stale asks on Mac and iOS: dismiss/decline an ask from the inbox, or fold asks older than N days into a collapsed "Older" group so they don't dominate Needs you.
Source: owner (/idea, 2026-11-25)
Inbox: 20261125T014930621131Z-0e829c4d#1

## B-458 · add an option to settings to have image clicks in chat open to…   [done]
Issue: #429
Type: bug
Report: add an option to settings to have image clicks in chat open to fullscreen mode by default
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-25)
Inbox: 20261125T020052683007Z-a078f62c#1
Done: 46edcf927 (landed a10dda60e; Settings ▸ General ▸ Chat toggle `leo.chat.imagesOpenFullWindow`, off by default; on opens chat images full-window). Mac only. D-1044..D-1046.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-458-1.png
Reviewed: accepted 2026-11-27 — a10dda60eb59

## B-459 · Flaky iOS CI test…   [done]
Issue: #430
Type: bug
Report: Flaky iOS CI test TaskScreensTests.theEditorStaysOutOfTheSideSafeAreaInLandscape (TaskScreensTests.swift:113): safe.minX read 0.0 instead of sideInset 60.0 on main ccd959deb (run 45655777690); same test passed on 896b31010. Likely landscape rotation/safe-area not settled before measuring; fix at cause (wait for the safe area to update), do not loosen the assertion.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-25)
Inbox: 20261125T170327309810Z-ccf06312#1
Done: d3d180eea (landed b1d377b02; openPrompt test helper waits for the animated push to settle and the view to have a window before measuring). iOS only. Local 6/6 and 10/10 repeats green; the loaded-CI flake isn't proven gone.
Verified: not visually verified — test-only iOS change
Reviewed: accepted 2026-11-27 — b1d377b0201f

## B-460 · Land bundled leo daemon bump to 0.88.1 (PR #427)   [done]
Issue: #431
Why: Owner wants daemon bump PRs handled by autopilot instead of by hand (2026-11-10); 0.88.1 carries the leo_brief guidance gate fix (leo #355).
Accept: The lane merges PR #427's head commit e36e77ca1b5246a7a8a95d3262419b6d613bcc98 (git fetch origin bump/leo-0.88.1) unchanged, so shipping autopilot marks the PR merged; macos/Bundled/LEO_VERSION reads 0.88.1; the macOS app builds and the bundled daemon tarball's sha256 matches and reports leo 0.88.1.
Out: Closing or merging PRs on GitHub; any code change beyond the bump.
Source: owner (/feature, 2026-11-25)
Inbox: 20261126T004750631657Z-337d9c02#1
Done: e36e77ca1 (PR #427 head, merged unchanged; landed 788909869; also carries 1ce2767d0, the 0.88.0 bump from PR #426's history). LEO_VERSION 0.88.1; v0.88.1 tarball sha256 matches and reports leo 0.88.1; app builds.
Verified: not visually verified — diff is only LEO_VERSION
Reviewed: accepted 2026-11-27 — 788909869baf

## B-461 · resetWindowSizeRestoresALaunchClampedSidebar fails 200 vs 199   [done]
Issue: #432
Type: bug
Report: resetWindowSizeRestoresALaunchClampedSidebar fails (200.0 vs 199.0, LeoFirstAttachWindowSizeTests.swift:274) on autopilot 482b9d787, base and lane alike — full suite is not green; fix at cause (measure the platform value, not a bare ±1)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-453)
Done: 3bea12625 (landed 493a2d6c3). Root cause: the test read the host's real leo.sidebarWidth, already at the 200 pt minimum; it now pins minimumWidth+100 and restores it. Full Mac suite 5278 green. D-1057..D-1058.
Verified: not visually verified — no UI change (one test file)

## B-462 · Row/Rows suites run slower on each repeat in one process   [idea]
Note: 26 s up to 73 s per run on repeat, same on old code — fixtures or surfaces probably pile up; suite speed (Engineering: keep the suite fast)
Source: autopilot polish (B-447)

## B-463 · leo-runtests.sh skips 129 host-tier suites   [idea]
Note: the script doesn't set TEST_RUNNER_LEO_HOST_TESTS=1, so its full suite skips host-tier suites including LeoContentFocusTests — merge-gate coverage gap
Source: autopilot polish (B-447)

## B-464 · Mac and iOS keep separate "Finished" inbox fallbacks   [idea]
Note: iOS ChatInboxCardView.swift:210 and Mac LeoInboxPresentation.swift:48 each hold their own "Finished" fallback; move it into LeoKit so they can't drift (Mac+iOS parity)
Source: autopilot polish (B-456)

## B-465 · Needs-you Inbox — dismiss blocked items   [done]
Issue: #433
Why: old blocked items (unanswered chat asks, stale permission prompts) pile up in the inbox with no way to clear them; the inbox should show only what really needs Evan (serves "what needs me" from the inbox spec)
Accept: a blocked row can be dismissed on Mac (button and ⌫) and iOS (swipe/button), and it disappears; a dismissed item reappears only when it changes (a new ask id, or a fresh needsInput transition after the agent did other work), tested; dismissal never answers or rejects anything for the agent; dismissal syncs between Mac and iOS through the existing lastSeen/unread mechanism, with the logic in LeoKit; an open chat ask also offers a non-default "Dismiss & cancel ask" that withdraws the ask so the agent stops waiting; asks or prompts from agents that are stopped or removed never appear (fix it if they do), tested; screenshots on both platforms
Out: snooze timers; archive history view; bulk "dismiss all blocked"; push-notification changes; project grouping
Source: owner (/feature, 2026-11-27)
Inbox: 20261127T204124818519Z-2f3878ad#1
Question: Ship plain Dismiss now and split "Dismiss & cancel ask" into a follow-up that needs a leo daemon route? I'd pick yes. On an isolated daemon, POST /chat/{agent}/messages/{id}/dismiss returns 400 "only a questions card can be dismissed" and the agent's leo_chat_ask stays blocked; withdraw/cancel/expire/close routes 404; only the agent-side leo_chat_ask_withdraw tool withdraws an ask, so cancel needs a client-callable withdraw route from the leo agent. Everything else (LeoKit dismissal + stopped-agent filtering, Mac button/⌫/menu, iOS swipe/button) is built and unit-tested but not yet reviewed or verified. Work kept on autopilot-shelved/B-465.
Answer: accept your recommendation (yes — ship plain Dismiss now; split "Dismiss & cancel ask" into a follow-up that needs a client-callable withdraw route from the leo daemon)
Done: d848c82ee 6bbdc0fed e37d63843 7ab9d5f13 9bdbd9d06 94acd0276 df53a42d7 8fd77b4e7 432123923 (landed 77cca5f72). Dismiss on Mac (button, ⌫, menu) and iOS (swipe, button, menu); cancel-ask split to B-466. D-1047..D-1056.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-465-1.png

## B-466 · Needs-you Inbox — "Dismiss & cancel ask" for open chat asks (split…   [idea]
Note: Needs-you Inbox — "Dismiss & cancel ask" for open chat asks (split from B-465; needs a client-callable leo daemon route to withdraw an ask)
Source: owner (/idea, 2026-11-27)
Inbox: 20261127T214652676145Z-40bd9764#2

## B-467 · iOS dismissTarget duplicates LeoKit's dismiss rule   [idea]
Note: iOS `dismissTarget` (ChatList.swift:400) re-implements LeoKit's `at: dismissAt ?? at`, and `dismissTapped` does nothing until the host's seen state loads — Mac+iOS rule: logic in LeoKit
Source: autopilot polish (B-465)

## B-468 · Mac ⌫ on last blocked row selects the unread finished row   [idea]
Note: after ⌫ dismisses the last blocked inbox row, selection lands on the unread finished row — VISION 1 keyboard-first; owner may prefer no selection
Source: autopilot polish (B-465)

## B-469 · [perf audit 2026-11-28, P1, Mac] Sidebar never idles with active…   [done]
Issue: #434
Type: bug
Report: [perf audit 2026-11-28, P1, Mac] Sidebar never idles with active agents: every agent_activity flush, turn completion, brief/usage event calls requestMetadataRefresh() (LeoSidebarFeed+Metadata.swift:26; callers in +Activity:57, +Turns:36/41, +Brief, +Appearance), and metadataRefreshPending chains the next full /state fetch the instant one finishes — back-to-back full /state fetch + decode + 6 index rebuilds per machine with ~50 agents. Each emit() (LeoSidebarFeed.swift:462) also republishes the whole snapshot so the SwiftUI List re-diffs continuously; agent_state_changed/spawned/stopped additionally refetch the full list (LeoSidebarFeed.swift:497-504, LeoPollScheduler.swift:147). Fix: trailing throttle (>=1 s between /state fetch starts), patch rows from event payloads where possible, skip emit() when the overlaid snapshot equals the last emitted one. Accept: an idle-ish fleet of 50 noisy agents does not fetch /state more than ~1/s; no visible sidebar staleness regression.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-28)
Inbox: 20261128T224712103509Z-215f0e21#1
Done: 72a030813 afcb73a84 (landed 221ccb621). Sidebar /state fetches throttled to a 1 s cooldown and identical emits skipped; list-refetch part split to B-485. D-1066..D-1068.
Verified: not visually verified — no UI change; Mac suite 5281 pass
Reviewed: accepted 2026-11-29 — 221ccb621a97

## B-470 · [perf audit 2026-11-28, P1, both] Chat image thumbnails decode…   [done]
Issue: #435
Type: bug
Report: [perf audit 2026-11-28, P1, both] Chat image thumbnails decode full-res with no cache. Mac: LeoChatImage does NSImage(contentsOf:) in .task(id:) on every row appearance (LeoChatAttachmentView.swift:148-151), LazyVStack recreates rows on scroll. iOS: ChatMessageCell.configure runs UIImage(contentsOfFile:)?.preparingThumbnail on the main thread every configure (ChatMessageCell.swift:302). Chats full of 5K screenshots -> repeated large decodes, hitches, hundreds of MB. Fix: shared LeoKit thumbnail loader using CGImageSourceCreateThumbnailAtIndex at display size, off-main, size-bounded NSCache keyed by URL+size (iOS ChatImagePageController.swift:129 already has the CGImageSource path).
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-28)
Inbox: 20261128T224712176901Z-c1dafcd7#1
Done: 0babd239f 2dedde1eb (landed 2a5d67a49). Shared LeoKit LeoChatThumbnailLoader: display-size CGImageSource decode off-main with size-bounded cache; Mac + iOS glue. D-1059..D-1062.
Verified: not visually verified — no isolated chat-with-image fixture; LeoKit 2249 + Mac 5278 tests pass, iOS sim build by implementer
Reviewed: accepted 2026-11-29 — 2a5d67a49a70

## B-471 · [perf audit 2026-11-28, P1, iOS] ChatThreadViewController.render()…   [done]
Issue: #436
Type: bug
Report: [perf audit 2026-11-28, P1, iOS] ChatThreadViewController.render() (ChatThreadViewController.swift:227) reconfigures every already-shown row (changed.contains || shownIDs.contains), not just changed ones, and the filter is O(n^2) since shownIDs is an Array; each reconfigure rebuilds all subviews (ChatMessageCell.swift:130). render runs on every live message, page load and fleet agent change (AppFeature+Routing.swift:138). Also ChatThread.merge (LeoFeatures/Features/ChatThread.swift:97) re-sorts the whole messages array per live event and loadOlder pages are never capped. Fix: reconfigure only changed IDs (Set), binary-insert new messages, cap/window older pages in memory.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-28)
Inbox: 20261128T224712248103Z-71cfe14f#1
Done: f72c22b9e e61938daa (landed c0724a666). iOS chat thread reconfigures only changed rows (ChatRowSignature, Set diff); ChatThread.merge binary-inserts; history cap split to B-484. D-1063..D-1065.
Verified: not visually verified — iOS-only perf refactor; 606 LeoFeatures tests pass, iOS app builds (Xcode 26.5)
Reviewed: accepted 2026-11-29 — c0724a66673d

## B-472 · [stability audit 2026-11-28, P1, iOS] Attaching a large file can…   [done]
Issue: #437
Type: bug
Report: [stability audit 2026-11-28, P1, iOS] Attaching a large file can jetsam the app: AttachmentPickerDelegate (ios/Leo/Chat/AttachmentPickerDelegate.swift:46,86,121) reads picked/pasted files whole with Data(contentsOf:) then rewrites them, and the upload reads them whole again (ChatClient.swift:69); no size check. A few-hundred-MB video/PDF needs 2-3x its size in RAM. Fix: FileManager.copyItem in the picker callback, enforce a size cap with a clear error, stream the upload from file (upload(fromFile:)).
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-28)
Inbox: 20261128T224712320850Z-8c14a1f1#1
Done: e0125f142 0f8bccf8d db37e0cc3 ed7fde3e5 (landed cd52cb34a). iOS attachments copied/streamed from file with the 50 MB cap checked before any bytes load; folders refused; pasted/camera images capped at attach. D-1079..D-1083.
Verified: not visually verified — iOS system picker flow not drivable here; LeoKit 2274, LeoFeatures 609, LeoTests 127 pass; Mac 5281 on earlier round
Reviewed: accepted 2026-11-29 — cd52cb34a5a0

## B-473 · [stability audit 2026-11-28, P2, LeoKit] LeoHTTP chunked decoder…   [done]
Issue: #438
Type: bug
Report: [stability audit 2026-11-28, P2, LeoKit] LeoHTTP chunked decoder crashes on a malformed chunk-size line: line.split(separator: ";")[0] (Packages/LeoKit/Sources/LeoKit/Daemon/LeoHTTP.swift:107) traps when the line is empty or ';'-only because split returns []. A bad proxy/daemon response crashes the app instead of throwing. Fix: split(omittingEmptySubsequences:false).first + Int(radix:16) guard, throw on failure; add a test with an empty chunk-size line.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-28)
Inbox: 20261128T224712399897Z-e01ac81e#1
Done: 5b53b2ee9 (landed 656684cf0). LeoHTTP chunked decoder throws on empty/';'-only/negative chunk-size lines instead of trapping; tests added. D-1069..D-1070.
Verified: not visually verified — no UI change; LeoKit 2251 + Mac 5281 pass
Reviewed: accepted 2026-11-29 — 656684cf014a

## B-474 · [perf audit 2026-11-28, P2, LeoKit] Remote SSE paths read one byte per…   [done]
Issue: #439
Type: bug
Report: [perf audit 2026-11-28, P2, LeoKit] Remote SSE paths read one byte per async iteration: LeoActivityClient.swift:228-231 (URLSession) and Remote/LeoHTTPSTransport.swift:113 do 'for try await byte in bytes' with append + suffix(2) per byte — one async hop per byte, multiplied per remote machine. Local socket path is chunked and fine. Fix: AsyncBytes.lines or a delegate delivering Data chunks.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-28)
Inbox: 20261128T224712477318Z-c6abb8fc#1
Done: a982026c0 (landed e6c3bd1a0). Remote SSE bodies read as network chunks via a per-task URLSessionDataDelegate stream instead of one async hop per byte. D-1071..D-1073.
Verified: not visually verified — no UI change; Mac suite 5281 pass
Reviewed: accepted 2026-11-29 — e6c3bd1a095b

## B-475 · [stability audit 2026-11-28, P2, LeoKit] Reconnect backoff resets on…   [done]
Issue: #440
Type: bug
Report: [stability audit 2026-11-28, P2, LeoKit] Reconnect backoff resets on every hello (LeoActivityClient.swift:294, ClientTools/LeoClientToolsSession.swift:206): a daemon that crash-loops (hello then drop) gets reconnected ~1/s forever with a fetchState per gap — battery/CPU drain on iOS and remote Mac machines. Fix: reset backoff only after the stream stays up N seconds. (Mac local socket uses manual Retry per D-048; check which paths still back off.)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-28)
Inbox: 20261128T224712553842Z-e61a4e6d#1
Done: d30325b45 0697c69c5 451adecf2 (landed f5e5ad58f). Reconnect backoff resets only after the stream stays up 30 s past hello (LeoActivityClient, LeoClientToolsSession, iOS Fleet); Mac local socket unchanged (manual Retry). D-1075..D-1078.
Verified: not visually verified — no UI change; LeoKit 2260, LeoFeatures 608, Mac 5281 pass
Reviewed: accepted 2026-11-29 — f5e5ad58f930

## B-476 · [perf audit 2026-11-28, P2, Mac] Long chat threads get slow:…   [done]
Issue: #441
Type: bug
Report: [perf audit 2026-11-28, P2, Mac] Long chat threads get slow: LeoChatTimeline merge rebuilds a whole-timeline dictionary and re-sorts per live message (LeoChatTimeline.swift:51-58); LeoChatThreadView.body rebuilds LeoChatTranscript.items over all messages on every scroll-metrics preference change (LeoChatThreadView.swift:23); every LeoChatMessageRow takes @ObservedObject chat so any LeoChatPaneModel publish invalidates all visible rows; LeoChatText link detection recomputes each URL offset from message start, uncached (LeoKit Chat/LeoChatText.swift:37-42, called from LeoChatMessageRow.swift:105). Fix: binary-insert, memoize items per timeline revision, pass per-row values not the model, running-offset link scan + per-message cache, cap loaded history.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-28)
Inbox: 20261128T224712632899Z-1a10796b#1
Done: 0199fc386 a42b9428e 38fffd50b dd54ecf8e 37bb1e4b6 6d7684130 (landed 613d496b8). Mac chat: binary-insert timeline merge (LeoChatTimeline moved to LeoKit), transcript rows built once per timeline change, attributed-text cache, rows no longer observe the pane model; LeoKit link scan linear-time. D-1087..D-1092.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-476-5.png
Reviewed: accepted 2026-11-29 — 613d496b8835

## B-477 · [perf audit 2026-11-28, P2, Mac/LeoKit] Plugin watchdog prevents idle:…   [done]
Issue: #442
Type: bug
Report: [perf audit 2026-11-28, P2, Mac/LeoKit] Plugin watchdog prevents idle: each plugin host runs a 4 Hz DispatchSource timer with no leeway calling proc_pid_rusage for its whole life, even when the app is backgrounded (LeoKit Plugins/LeoPluginWatchdog.swift:46, LeoPluginHostConnection.swift:265). Fix: add leeway (~100 ms) and drop to 1 s (or pause) while no handler call is pending.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-28)
Inbox: 20261128T224712714545Z-a7b90c25#1
Done: d7a1c14b7 0efb8a6cc (landed 33aaede55). Plugin watchdog polls at 1 s with 100 ms leeway while no handler is pending, fast poll only during handler calls. D-1084..D-1086.
Verified: not visually verified — no UI change; Mac 5282, LeoKit 2276 pass
Reviewed: accepted 2026-11-29 — 33aaede55cb3

## B-478 · [perf audit 2026-11-28, P2, Mac] Every voice-note chat row runs…   [done]
Issue: #443
Type: bug
Report: [perf audit 2026-11-28, P2, Mac] Every voice-note chat row runs TimelineView(.periodic(by: 0.25)) even when nothing plays (LeoChatAttachmentView.swift:188) — ~80 view updates/s with 20 voice notes on screen. Fix: only use the TimelineView while player.isPlaying.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-28)
Inbox: 20261128T224712796683Z-4ebbb853#1
Done: 51aeff120 (landed 19201ba4e). Voice-note progress TimelineView ticks only while playing (custom TimelineSchedule). D-1093..D-1095.
Verified: not visually verified — no UI change; Mac 5284 pass
Reviewed: accepted 2026-11-29 — 19201ba4e12c

## B-479 · [stability audit 2026-11-28, P2, Mac] Relaunch can freeze silently:…   [done]
Issue: #444
Type: bug
Report: [stability audit 2026-11-28, P2, Mac] Relaunch can freeze silently: LeoSingleInstance.waitForExit (LeoSingleInstance.swift:141) blocks on kevent with no timeout on the main thread before any UI. If the old copy hangs during quit and the user relaunches, the new copy shows nothing. Deliberate per the 'principle 5' comment (B-118 context), so fix as UX: after ~5 s show the existing can't-start alert with a 'Force quit the old copy' option.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-28)
Inbox: 20261128T224712890821Z-b91639fb#1
Done: 1b139a93d 603d8f804 61b4ea2de ba11075d4 (landed dc0321fb7). After 5 s waiting on a quitting old copy, a 'Leo can't start yet' alert offers Keep Waiting (default) / Quit / Force Quit; closes itself when the old copy exits. Button clicks not GUI-driven (unit-tested). D-1096..D-1100.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-479-1.png
Reviewed: accepted 2026-11-29 — dc0321fb7692

## B-480 · [stability audit 2026-11-28, P2, Mac] LeoSidebarFeed.bufferedActivity…   [done]
Issue: #445
Type: bug
Report: [stability audit 2026-11-28, P2, Mac] LeoSidebarFeed.bufferedActivity (LeoSidebarFeed.swift:361) grows one entry per activity event while recovering is true, unbounded: if the stream stays up but the list refresh keeps failing (host list endpoint 500s), recovering never clears and memory grows. Fix: keep only the latest entry per agent (or reuse activityCoalescer).
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-28)
Inbox: 20261128T224712966059Z-2c1de090#1
Done: f8530e444 (landed c3a073af2). Sidebar feed's recovery activity buffer bounded to the latest event per agent (reuses LeoActivityCoalescer). D-1101..D-1103.
Verified: not visually verified — no UI change; Mac 5302 (1 unrelated flake, passed on rerun)
Reviewed: accepted 2026-11-29 — c3a073af2412

## B-481 · [stability audit 2026-11-28, P2, Mac] LeoTunnel start() error paths…   [done]
Issue: #446
Type: bug
Report: [stability audit 2026-11-28, P2, Mac] LeoTunnel start() error paths call terminateAndWait, which Thread.sleep-polls up to 1 s on the Swift concurrency cooperative pool (LeoTunnel.swift:143, :344). Several machines failing at once (wake from sleep, network blip) starve the pool for ~1 s each. Fix: run terminateAndWait on a GCD queue like LeoMachineConnection.terminate.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-28)
Inbox: 20261128T224713046987Z-932f226d#1
Done: dca5d8387 807bd4d68 (landed 31fb8eeb1). LeoTunnel waits for a failed child's exit off the cooperative pool (shared GCD helper); cancel only queues termination. D-1105..D-1108.
Verified: not visually verified — no UI change; Mac 5304 pass
Reviewed: accepted 2026-11-29 — 31fb8eeb1387

## B-482 · [stability audit 2026-11-28, P2, iOS] ChatList loadOpenAsks .run has…   [done]
Issue: #447
Type: bug
Report: [stability audit 2026-11-28, P2, iOS] ChatList loadOpenAsks .run has no cancellable id (LeoFeatures/Features/ChatList.swift:334) but re-fires on every Chats entry and daemon .connected (AppFeature.swift:149, :182); a reconnect while Chats is open can land a stale openAsksResponse after a newer one and show outdated asks. Fix: .cancellable(id: per daemonID, cancelInFlight: true).
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-11-28)
Inbox: 20261128T224713128013Z-8d3225a5#1
Done: a394e10cc (landed e06194061). ChatList open-asks load is cancellable per daemon with cancelInFlight, so a superseded response can't overwrite a newer one. D-1104.
Verified: not visually verified — no UI change; LeoFeatures 610, LeoKit 2297 pass, iOS build ok
Reviewed: accepted 2026-11-29 — e06194061704

## B-483 · Mac chat thumbnail stays soft after moving between 1x and Retina screens   [idea]
Note: LeoChatImage .task(id: url) doesn't re-run when displayScale changes, so the thumbnail stays soft until the row is rebuilt; key the task on url + scale.
Source: autopilot polish (B-470)

## B-484 · Chat (iOS + Mac): cap or window older loadOlder pages kept in memory   [idea]
Note: In-memory chat history grows without bound in long threads (ChatThread messages); needs a scroll-anchoring and hasMore design before building. Split from B-471.
Update (2026-11-28): Mac needs the same cap — B-476 left the Mac history cap out for the same scroll-anchoring/hasMore reason.
Source: autopilot polish (B-471)

## B-485 · Mac sidebar: agent_state_changed/spawned/stopped still refetch the full agent list   [done]
Issue: #448
Type: bug
Report: Left over from B-469 — agent_state_changed/spawned/stopped events still trigger a full agent-list refetch per 100 ms burst (LeoSidebarFeed.swift:497-504, LeoPollScheduler.swift:147), and fetchActivityState does its own baseline /state fetch; with ~50 flapping agents the list is refetched continuously. Fix: patch rows from the event or lengthen/throttle the coalescing window like B-469's /state cooldown.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-469)
Done: db79ef6d9 325b25944 7321ab117 (landed 601f8c901). Event-driven sidebar list refetches throttled with a 1 s cooldown (one in flight, starts ≥1 s apart); repro test shows 10→1 refetches for a flapping fleet. D-1109..D-1113.
Verified: not visually verified — no UI change, only list-fetch cadence; Mac 5527 pass
Reviewed: accepted 2026-12-03 — 601f8c901865

## B-486 · iOS app target fails to build on Xcode 27.2 (WebKit geolocation delegate)   [done]
Issue: #449
Type: bug
Report: iOS app target fails to build on Xcode 27.2: ios/Leo/AgentBrowser/LeoIOSBrowserTabs.swift:207 — WebKit geolocation delegate signature vs the @objc selector. Blocks every iOS build and TestFlight on the current toolchain (found by B-472's verifier).
Update (2026-11-28): the Mac app hits the same Xcode 27.2 error at macos/Sources/Features/Leo/AgentBrowser/LeoAgentBrowser.swift:424 (WKUIDelegate geolocation) — found by B-477; fix both platforms.
Update (2026-12-03): accept your recommendation (retry next run as a re-verify of that commit)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-472)
Question: runner timed out after 3h — last known step: integrated (merge ad07df200) and in review/verify; lane's last commit 5711b8431 fix(B-486): gate the agent-browser geolocation delegate on the Xcode 27 SDK (Mac + iOS). I'd pick: retry next run as a re-verify of that commit. Work kept on autopilot-shelved/B-486.
Answer: accept your recommendation (retry next run as a re-verify of that commit)
Reviewed: accepted 2026-12-05 — b667daa627e4

## B-487 · Mac test LeoUnixSocketTransportTests.secondReceiveChunk… can hang the suite 900 s   [idea]
Note: Known NWConnection silent-hang mode; add a per-test timeout so a hang fails fast instead of eating the whole Mac suite run. Flaky CI/test runs, no user-visible effect.
Source: autopilot polish (B-472)

## B-488 · iOS: add an AttachmentPickerDelegate test for copy + size-cap rejection   [idea]
Note: B-472's copyItem path and size-cap error are covered only via LeoKit intake/transport tests; an iOS-side test would guard the attach fix against regression.
Source: autopilot polish (B-472)

## B-489 · iOS LeoFeatures TerminalTests flake under host load   [idea]
Note: 6 timing issues on a loaded first run, passed on rerun (seen during B-472 verify); likely real-clock waits — inject a clock. Suite stability, no user-visible effect.
Source: autopilot polish (B-472)

## B-490 · Mac chat: Load Earlier spinner can stick after a failed fetch   [blocked]
Issue: #450
Type: bug
Report: loadOlder() returns before isLoadingOlder = false on a failed fetch, so a user who hits a network error sees the Load Earlier spinner stuck (pre-existing; found by B-476's verifier).
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-476)
Question: couldn't reproduce — two new tests pass on unmodified code: a failed older-page fetch clears isLoadingOlder, sets loadError, keeps hasMore and lets a retry succeed; a loadOlder superseded by a resync never leaves the spinner up. LeoChatPaneModel.swift:176-178 clears isLoadingOlder before apply(.failure); every loadToken bump clears it too; iOS ChatThread.swift:315-322 clears it on success and failure. Reply "B-490: close" to close it, or "B-490: <more detail>" to retry (e.g. whether the fetch failed with a task filter set or across a reconnect). Work kept on autopilot-shelved/B-490.
Answer:

## B-491 · SSH failure diagnostics (Mac only) — capture ssh stderr from…   [idea]
Note: SSH failure diagnostics (Mac only) — capture ssh stderr from tunnel/connection test/one-off calls, classify (agent unreachable, agent refused/1Password locked, publickey denied, passphrase needed under BatchMode, host key, network), detect 1Password via `ssh -G` identityagent, surface actionable message + Retry/Copy error on machine status & Settings ▸ Machines. Fixes silent failure when 1Password agent is locked/denies. Out: agent settings, IdentityAgent injection, iOS.
Source: owner (/idea, 2026-12-02)
Inbox: 20261130T134955849089Z-1e465649#1

## B-492 · clicking reply on macos in the chat should focus the text field…   [done]
Issue: #456
Type: bug
Report: clicking reply on macos in the chat should focus the text field automatically
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-12-02)
Inbox: 20261130T153216416780Z-2f8a2b45#1
Done: 3c4f011cf (landed 3d6e67e24). Reply on a Mac chat task card focuses that window's composer via a window-scoped replyToChatMessage action; repro test failed before the fix. D-1114..D-1115.
Verified: not visually verified — Reply appears only on task-card messages in real agents' chats; no scratch agent with one. Mac 5528 pass
Reviewed: accepted 2026-12-03 — 3d6e67e24ab6

## B-493 · usage plugin gets only model, no token counts, for harnesses that…   [done]
Issue: #457
Type: bug
Report: usage plugin gets only model, no token counts, for harnesses that report no cost (antigravity, opencode, codex): LeoPluginUsageSnapshot.session (macos LeoPluginUsageSnapshot.swift ~:56) drops the whole session object when isSessionCostReported is false; send tokens without cost instead (Mac only)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-12-02)
Inbox: 20261130T180042401433Z-c16d3a70#1
Done: 54e895bcb (landed f632dfedf). Usage plugin session keeps token counts when the harness reports no cost; only costUsd is omitted (SDK costUsd optional; Status plugin hides a missing cost). D-1116..D-1120.
Verified: not visually verified — plugin data contract only; LeoKit 2561, Mac 5528, Status vitest 80 pass
Reviewed: accepted 2026-12-03 — f632dfedf047

## B-494 · badge count is impossible to clear. not sure where the counts even…   [done]
Issue: #458
Type: bug
Report: badge count is impossible to clear. not sure where the counts even come from
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-12-02)
Inbox: 20261202T004509132518Z-1834ec67#1
Done: 93a8bf52a (landed 389c767d6). Mac Dock badge count skips stopped agents, whose leftover attention could never be cleared; root cause inferred from code; two new tests failed before the fix. D-1121..D-1123.
Verified: not visually verified — fixture tests (debug app talks to the real daemon); Mac 5530 pass
Reviewed: accepted 2026-12-03 — 389c767d66d4

## B-495 · autocomplete for skills and actions like clear etc in leo chat on…   [idea]
Note: autocomplete for skills and actions like clear etc in leo chat on macos and ios
Source: owner (/idea, 2026-12-02)
Inbox: 20261202T005525438090Z-227fc125#1

## B-497 · onboarding shouldnt block on signing into coding agents   [done]
Issue: #459
Type: bug
Report: onboarding shouldnt block on signing into coding agents
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-12-02)
Inbox: 20261202T020229327523Z-f5289fc5#1
Done: 5ce6f0d98 (landed 2011513a7). First-run setup no longer blocks on coding-agent sign-in: an installed but signed-out agent anchors the plan; only none-installed blocks Continue; Sign in… kept, copy says it can wait. D-1124..D-1126.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-497-1.png
Reviewed: accepted 2026-12-03 — 2011513a7fa5

## B-500 · increase chat file size limit   [done]
Issue: #460
Type: bug
Report: increase chat file size limit
Update (2026-12-03): drop
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-12-02)
Inbox: 20261202T152332029167Z-3e1bb4b6#1
Question: couldn't reproduce — the app cap already equals the daemon cap: LeoChatUpload.maximumBytes = 50 MB (LeoKit, both platforms) and leo's internal/chat/files.go MaxFileBytes = 50 << 20 (request body cap follows it). Raising only the app cap would just move the rejection to the server. To raise it, the leo daemon needs a new MaxFileBytes (e.g. 200 or 500 MB; also check the upload streams to disk and the remote/relay path allows large bodies), then the app is a one-line change. Reply "B-500: close" to close it, or "B-500: <more detail>" to retry (e.g. "B-500: leo raised MaxFileBytes to N MB, match it"). Work kept on autopilot-shelved/B-500.
Answer: drop

## B-504 · right click on the agents in a tiles section doesnt seem to show the…   [done]
Issue: #461
Type: bug
Report: right click on the agents in a tiles section doesnt seem to show the context menu for the correct agent
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-12-02)
Inbox: 20261202T232833828365Z-77744656#1
Done: 9100c1875 (landed 5091b6a4e). Right-click on a tile, chip or Focus card in a tiles section now opens that agent's menu, not the first agent's. D-1129..D-1130.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-504-2.png (Tiles/Chips/Focus right-click on non-first agents; Focus card body and Compact not exercised; Mac 5534 pass)
Reviewed: accepted 2026-12-03 — 5091b6a4e66c

## B-505 · on macos sometimes the chat covers up the terminal instead of…   [done]
Issue: #462
Type: bug
Report: on macos sometimes the chat covers up the terminal instead of shrinking the width so it wraps
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-12-02)
Inbox: 20261202T233034464646Z-9a0d859d#1
Done: 015522c41 (landed 4cd1a0f53). Mac chat now sits beside the terminal (terminal narrows and wraps) whenever both minimums fit (801 pt), instead of covering it below a hard-coded 1000 pt. D-1127..D-1128.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-505-2.png (stopped-agent placeholder; live reflow not seen; width arithmetic unit-tested; Mac 5533 pass)
Reviewed: accepted 2026-12-03 — 4cd1a0f53ec3

## B-506 · agents havent really been using the leo app task function well…   [done]
Issue: #463
Type: bug
Report: agents havent really been using the leo app task function well especially for determinate tasks. i almost never see them unless i explicitly ask and my agents run things that are determinate all the time
Update (2026-12-03): accept your recommendation (send it as written via leo_send_message to the leo agent)
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: owner (/issue, 2026-12-02)
Inbox: 20261202T233438144396Z-6c19d190#1
Question: no app defect — determinate progress decodes and renders correctly; nothing in this repo injects leo_progress guidance. The cause is the leo daemon's ProgressGuidance (internal/leomcp/leomcp.go:118): "Long shell commands already appear automatically" tells agents they're covered (auto tasks are indeterminate), the "minute or two" threshold and "when you can say how far along you are" caveat let them skip it, and percent is the only determinate input. Send the leo agent a replacement ProgressGuidance: report known-size work (N files/tests/items/steps) with leo_progress from the start — title + percent (done/total×100), counts in status ("Item 12/40"), finish with succeeded|failed|cancelled; prefer determinate over indeterminate; the auto shell task is only an elapsed-time spinner and your report replaces it; don't wait to be asked, report anything over ~30 s. Optional: done/total args computed by the daemon. I'd pick: send it as written via leo_send_message to the leo agent. Work kept on autopilot-shelved/B-506.
Answer: accept your recommendation (send it as written via leo_send_message to the leo agent)

## B-509 · Chat layout briefly reports covering at launch (observedContentWidth starts at 0)   [done]
Issue: #467
Type: bug
Report: Chat layout briefly reports covering at launch (observedContentWidth starts at 0) — LeoWindowSession.observedContentWidth is 0 until onAppear, so currentChatLayout briefly reports the covering layout at launch; focus routing and the toolbar view-switch highlight can be briefly wrong (panes unaffected).
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-505)
Reviewed: accepted 2026-12-05 — 2fc33837a7cb

## B-512 · Tiles right-click opens the first agent's menu on macOS 13.0–14.3   [done]
Issue: #466
Type: bug
Report: Tiles right-click opens the first agent's menu on macOS 13.0–14.3 — B-504's LeoSecondaryClickMenu uses NSHostingMenu (macOS 14.4+); the deployment target is 13.0, so older systems keep the old shared .contextMenu and grid tiles, chips and cards still open the first agent's menu. A hand-built NSMenu fallback would fix it.
Accept: A failing test reproduces the report; it passes after the fix; nothing else regresses.
Source: autopilot bug (B-504)
Reviewed: accepted 2026-12-05 — eb3973d4dd6e

## B-496 · iOS prompt box and interrupt, compact, and clear controls (B-262 parity)   [done]
Issue: #464
Why: Drive an agent from the phone without opening the terminal; iOS half of B-262 (Mac done), reopens B-256 for iOS
Accept: sending from the iOS box POSTs /api/v1/agents/{name}/message and the turn appears on the agent; interrupt, compact, and clear controls hit their endpoints, with clear behind a confirmation; a 401/403 for a non-operator token shows an inline error and disables the controls; shared request logic lives in LeoKit, reused by Mac
Out: autocomplete (parked idea); attachments; rich multi-line editing; offline message queueing
Source: owner (/feature, 2026-12-02)
Inbox: 20261202T010541222221Z-9a59aa1d#1
Done: 44d24b9d6..e0237e1fe (landed 746f61e7c). iOS agent detail gets a one-line prompt box plus Compact and Clear (Clear confirmed) with inline feedback; a 401/403 token shows an inline error and disables controls until Retry. Control wire, availability, copy and denial check moved to LeoKit and reused by Mac. D-1131..D-1137.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-496-1.png (simulator against isolated daemon; Compact/Clear rows under denial, Interrupt flow and live end-to-end not seen on screen; LeoKit 2580, LeoFeatures 689, Mac 5523 pass)
Reviewed: accepted 2026-12-03 — 746f61e7cc3c

## B-498 · Sidebar Sections follow-up (Mac): if a hand test shows agent…   [idea]
Note: Sidebar Sections follow-up (Mac): if a hand test shows agent drag-and-drop still works only once per launch, replace the SwiftUI List .onDrag row source with an AppKit NSDraggingSource overlay and keep the existing drop delegate. A vanilla SwiftUI List reproduces the problem under Peekaboo; see docs/specs/2026-12-01-sidebar-sections.md.
Source: owner (/idea, 2026-12-02)
Inbox: 20261202T134739316784Z-bce138c2#1

## B-499 · Sidebar Sections iOS editing (deferred from v1): create, rename,…   [idea]
Note: Sidebar Sections iOS editing (deferred from v1): create, rename, reorder, and delete sections and change density on iOS. Mac-only in v1; see docs/specs/2026-12-01-sidebar-sections.md.
Source: owner (/idea, 2026-12-02)
Inbox: 20261202T134739392277Z-2ca09b7c#1

## B-501 · Sidebar Sections: per-section sort option (e.g. manual / name / recent…   [idea]
Note: Sidebar Sections: per-section sort option (e.g. manual / name / recent activity / status), set from the section header menu, stored on the daemon section (needs leo daemon schema field), Mac + iOS display
Source: owner (/idea, 2026-12-02)
Inbox: 20261202T164226996172Z-21279ea5#1

## B-502 · iOS section Activity sort lacks the Mac's active-streak anti-churn…   [idea]
Note: iOS section Activity sort lacks the Mac's active-streak anti-churn tier (needs activeSince on iOS)
Source: owner (/idea, 2026-12-02)
Inbox: 20261202T193154244836Z-e768977d#1

## B-503 · iOS section Activity sort only refreshes on /state snapshots; live…   [idea]
Note: iOS section Activity sort only refreshes on /state snapshots; live agentActivity events don't update lastActivityAt (Fleet.swift ~734). Fold into the iOS activeSince/streak follow-up.
Source: owner (/idea, 2026-12-02)
Inbox: 20261202T202349482363Z-5f7c4b45#1

## B-507 · External usage plugin shows "$NaN" when session cost is missing   [idea]
Note: blackpaw-studio/leo-plugin-usage may call formatMoney(session.costUsd) unguarded; since B-493 costUsd is optional for codex/opencode/antigravity, so it would show "$NaN" until it handles a missing cost (VISION 2).
Source: autopilot polish (B-493)

## B-508 · Sidebar row badge still shows leftover attention for stopped agents   [idea]
Note: after B-494 the Dock count skips stopped agents but the sidebar row badge doesn't, so row and Dock disagree — VISION 2 (calm, only actionable attention).
Source: autopilot polish (B-494)

## B-510 · Chat still covers the terminal when the terminal column is under 801 pt   [idea]
Note: narrow window plus wide sidebar, or the editor/Files dock open, still puts chat over the terminal; splitting there means lowering the 480/320 minimums — a design call (VISION 6).
Source: autopilot polish (B-505)

## B-511 · Chat image bubble and timestamp clipped at the 320 pt minimum chat width   [idea]
Note: at 320 pt the image bubble's right edge and timestamp clip ("9:3"); not checked whether it predates B-505.
Source: autopilot polish (B-505)

Done: no code change — ProgressGuidance replacement sent to the leo agent via leo_send_message (2026-12-04, owner-approved); the daemon change lands in leo.
Done: closed — dropped by owner (2026-12-03); app cap already matches the daemon cap.
Done: 40e2c13b6 (lane merge 2fc33837a). Decisions D-1141..D-1143.
Verified: not visually verified — the change only affects state before the first layout pass; full Mac suite 5525 pass, both new tests pass
Done: 58eca3bfd 3664b5e85 3d2c6034e (lane merge b667daa62). Decisions D-1138, D-1144..D-1147.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-486-1.png (launch smoke of the Xcode 27.2 build; geolocation prompt not driven; Mac 5526 pass on 26.3, iOS browser tests 27.2 + 26.5 pass)
Done: 6c18cc2a2 7bee01005 ae72ef87d (lane merge eb3973d4d). Decisions D-1148..D-1152.
Verified: /Users/evan/.leo/agents/leoterm/.git/autopilot/worktree/.autopilot/shots/B-512-0.png (14.4+ menus on screen; the 13.0–14.3 NSMenu fallback is covered only by the leoUsesHostedMenu seam test; Mac 5529 pass)
## B-513 · iOS: review what an agent changed (Changes review on iOS)   [idea]
Note: the Mac IDE Changes review (docs/specs/2026-12-05-ide-changes-review.md) keeps its scope/diff model, hunk classification, patch building, review comments and message formatting in LeoKit, so an iOS surface (read the diff, comment on lines, Send Review to the agent) can reuse them; the UI would be UIKit + TCA with touch-first hunk and comment affordances. Mac only for now.
Source: Changes review spec (platform call)
Also: per-turn diff and Undo Turn (docs/specs/2026-12-21-per-turn-diff-undo.md) shipped Mac-only. Its wire types and client are in LeoKit (`Turns/`); iOS needs the turn list, the turn diff and Undo/Redo in UIKit.

## B-514 · iOS: an agent's dispatches (count and list)   [idea]
Note: the Mac grid sections (Tiles, Chips, Focus) show a dispatch count and list the dispatches on hover (docs/specs/2026-12-22-section-dispatch-hover.md). iOS has no hover: decode dispatch events, show `LeoDispatchCount` (already in LeoKit) on the agent, and add a Dispatches submenu to the long-press menu. UIKit + TCA.
Source: section dispatch hover spec (platform call)
