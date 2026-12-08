# Leo IDE Step 5: Navigation (Quick Open, Go to Symbol, Project Search) implementation plan

Spec: `docs/specs/2026-12-05-ide-navigation.md` (the "spec"). Where this plan and the spec disagree, the spec wins. Context: `docs/specs/2026-12-05-ide-overview.md` (the exec layer, lines 43–78; the workspace model, lines 80–85). Mockups: `docs/mockups/2026-12-05-ide-editor/png/` 03a, 03b and 04 (HTML sources sit next to them).

**Platform call: Mac only for the UI.** The new LeoKit code is pure and must still build for iOS: `xcodebuild -scheme LeoKit -destination 'generic/platform=iOS' build`. That code is the path matcher, the Quick Open query parser, the file-list source and walker, the replace planner, the glob-field parser, symbol kinds and search streaming. iOS has no editor, so nothing goes on the backlog.

## What main already has (056128aef), and the gaps

- **LeoKit search layer (built in step 1; mostly done):**
  - `Navigation/LeoSearchQuery` (:4) holds pattern, regex, case, word and globs. `maxMatches` is 10,000 and `maxFiles` is 2,000.
  - `LeoSearchCommand.ripgrep/gitGrep/files` (:9, :22, :33). Each glob is welded to its flag (`--glob=`), and the pattern always follows `-e`.
  - `LeoRipgrepJSONParser.consume(_:)/finish()` (:47, :62) and `LeoGitGrepParser` (lines run plus `-o` run) take input in chunks. UTF-16 ranges and lossy paths are handled.
  - Tests: `Tests/LeoKitTests/Navigation/LeoSearch{Command,Parser}Tests.swift`, with rg 15.2.0 fixtures.
  - **Gaps:**
    - The rg parser drops the `summary` record (:85), so there is no "Searched N files".
    - There is no glob-field parser for "macos/**, docs/**".
- **`LeoGitWorkspace`** (`Git/LeoGitWorkspace.swift`):
  - `listFiles()` (:337) has a 200,000 cap, `isTruncated` and lossy paths. **In a repo it runs `ls-files` from the repo root, not the workspace folder.** It has no callers yet.
  - `search(_:)` (:357) does rg → git grep fallback in a repo, then caps.
  - **It is buffered.** `LeoCommandRunner.run` returns all of stdout (`Exec/LeoCommand.swift:59`), and search output stops at 16 MiB (`LeoCommandLimits.swift:12-18`). So a broad query fails as `.outputTooLarge` instead of showing "the first 10,000". Nothing streams.
- **Exec:**
  - Local: `LeoLocalCommandRunner`. Remote: `LeoSSHCommandRunner` (ControlMaster).
  - Both sit on `Workspace/LeoExecProcess.swift`, which uses a process group and kills it on cancel or timeout.
  - The per-host 4-permit `LeoCommandLimiter` is wrapped by `LeoLimitedCommandRunner`.
  - `.toolMissing("rg")` comes from `LeoExecutableLookup` locally and from exit 127 remotely.
  - Test doubles: `LeoFakeCommandRunner` and `LeoTestProcessRunner` (`Tests/LeoKitTests/Support/`).
- **Files:**
  - `LeoFileAccess` has `list`, `stat`, `read(_:maxBytes:)` and `write(_:to:expecting:) -> LeoFileStat` (:12–47).
  - `LeoFileVersion {modified, size}` (:139).
  - There is no tree walker.
- **Symbols:**
  - `LeoSyntax/LeoTreeSitterDocument.outline()` (:152) returns `Symbol {name, kind, line}` (:30). It has no range, container or signature.
  - Internally, `Definition` (:170) keeps the declaration range.
  - **Tags queries exist only for Python and JavaScript.** The bundled grammars are JS, Python and YAML, so Swift has no tree-sitter symbols (open question 2).
  - The jump bar exists: `LeoJumpBarView`, LeoKit `Editor/LeoJumpBar.outline(_:)` (:65) and the popover `LeoSymbolOutlineViewController`, opened from `LeoEditorPaneViewController+Status.swift` (~:116).
- **Editor:**
  - `LeoEditorTabs.open(_:line:column:mode:…)` (:137) already opens at a line and column through `LeoEditorReveal` → `textView.reveal(line:column:)` (`LeoEditorTextView.swift:294`, which moves the caret).
  - `LeoEditorOpenMode {user, background}` (:16).
  - `recents` (limit 10, `@Published`, :39).
  - **Missing:**
    - an editor split or "other group" (open question 1);
    - scrolling without moving the caret;
    - saving and restoring the scroll position;
    - a range highlight.
  - `LeoReloadHighlightOverlay` (`Editor/Reload/`) draws fading CALayer bands for line ranges, without touching storage.
- **Navigator:**
  - `LeoNavigatorMode {files, changes}` (`Changes/UI/LeoNavigatorMode.swift:4`), switched through `LeoNavigatorModeSwitcher`.
  - There is no Search mode and no public "reveal path".
  - "Modified" data is in `LeoChangesModel.gitBadges` (repo-relative, :53). It is mapped to the browser through `LeoGitBadgeKeys` and `workspacePrefix()` (`LeoRowPanes.swift:271-281`).
  - Nothing fires when a refresh adds or deletes files.
- **Menus and keys** (`MainMenu.xib`, validated by `validateLeoEditorMenuItem`):
  - **⇧⌘O is taken** by "Open File in Editor…" (:637).
  - ⌘P is free.
  - **⇧⌘F, ⌘G and ⇧⌘G are Ghostty terminal defaults** (`end_search`, `navigate_search`).
  - In the editor, ⌘F, ⌘G and ⇧⌘G belong to `LeoFindableTextView.finderAction` (:40).
- **Name clash:** the app already has `enum LeoFuzzyMatcher` (`Sidebar/LeoFuzzyMatcher.swift:11`) for agent rows. A LeoKit type with the same name would be shadowed silently inside the app module.
- **Tests and fixtures:**
  - `macos/scripts/leo-runtests.sh` has the `changes-review` and `agent-edit` groups.
  - `scripts/tart/leo-tests-262.sh [--all|--group]` exists.
  - The fixture pattern to copy is `LEO_AGENT_EDIT_FIXTURE` plus the distributed notification `…agent-edit-fixture.step` (`Editor/LeoAgentEditFixture.swift`).
  - `scripts/ide-fixtures/capture-rg-fixtures.sh` exists.
  - There is no navigation fixture.

## Plan decisions (within the spec)

1. **The matcher is `LeoPathFuzzyMatcher`.** The spec's `LeoFuzzyMatcher` would be shadowed by the Sidebar type inside the app. Step 12 records the rename in the spec.
2. **Quick Open lists the workspace folder, not the repo.** `listFiles(scope:)` gains `.workspace`, which runs `git ls-files -co --exclude-standard -z` with `directory` set to the workspace folder (git prints cwd-relative paths). The existing repo-root form stays as `.repository`. This keeps "searching outside the agent's workspace" a non-goal, and it matches search, which already runs in the workspace folder.
3. **Search streams.** A new `LeoStreamingCommandRunner` protocol:
   - `stream(_ command: LeoCommand) -> AsyncThrowingStream<Data, any Error>`. It finishes with the exit status or throws `LeoCommandError`.
   - Local and SSH runners implement it on top of `LeoExecProcess`. The limiter's permit is held until the stream ends.
   - Cancelling the consuming task kills the process group.
   - `LeoGitWorkspace.searchStream(_:) -> AsyncThrowingStream<LeoSearchUpdate, any Error>` yields `.file(LeoSearchFileResult)`, then `.finished(LeoSearchSummary)`. The summary holds the engine (rg or git grep), the searched-file count (rg `summary.stats.searches`; nil for git grep), the elapsed time from an injected clock, and `isTruncated`.
   - At either cap it stops the process. That is how "Showing the first 10,000 matches" appears instead of `.outputTooLarge`.
   - The git grep fallback streams the lines run. When it is truncated, the `-o` run is limited to the kept files as `:(literal)` pathspecs.
   - The buffered `search(_:)` stays, but its implementation drains the stream.
4. **Invalid regex.** rg rejects a bad pattern before it searches: exit 2, no output, message on stderr. The model shows the first line of stderr inline under the field, and no results. With `.*` off, nothing is ever invalid.
5. **Counts.**
   - The results list and its strikethrough/replacement rendering use rg's ranges, and the button reads "Replace All · N in M Files" from rg's counts.
   - The editor banner for an open file counts with the planner, run on the buffer.
   - Replace All's confirmation sheet shows the planner's counts, run on the real content (spec step 1). Acceptance 4 is measured against that sheet.
6. **The replace preview in the editor draws decorations only.** Matches planned on the buffer get a strike style through TextKit 2 rendering attributes, with no `NSTextStorage` edits and no layout invalidation beyond redisplay. Inline ghost text for the replacement is open question 3.
7. **Literal mode:** the pattern goes through `NSRegularExpression.escapedPattern`, and the replacement through `escapedTemplate` (so `$1` stays literal). Whole word wraps the pattern in `\b…\b`. Match case off maps to `.caseInsensitive`.
8. **Undo Replace All.**
   - For each written file it keeps (path, original data, the `LeoFileStat` returned by the write). It restores with `write(original, expecting: writtenVersion)`.
   - For each open buffer it undoes the replace group only if that group is still the top of the buffer's undo stack.
   - Every file or buffer it can't restore is reported.
9. **Keeping the file list fresh.** The cache refreshes in the background on every Quick Open, and again when the *key set* of the row's `gitBadges` gains or loses untracked, added or deleted entries. That is the only Changes signal main has, so no new hook is needed.
10. **Key bindings.**
    - ⌘P is Quick Open.
    - **⇧⌘O becomes Go to Symbol.** "Open File in Editor…" keeps its menu item without a shortcut, since Quick Open supersedes it.
    - ⇧⌘F is Project Search.
    - ⌘G/⇧⌘G step through search results when the Search navigator was the last navigator focused and the editor's find bar is closed. Otherwise the existing finder behaviour runs.
    - While a terminal surface is first responder, Ghostty's bindings still win, so terminal search is unchanged.
11. **Quick Open is a view overlay in the editor column**, which is what "NSPanel-style" means here, not a separate window. Focus stays in the window, and the overlay appears in captures.
12. **Go to Symbol preview.**
    - New `LeoEditorTextView.scrollPosition` / `restore(_:)` and `preview(line:)`, which scrolls the line into view and shows a non-fading band through a generalised `LeoReloadHighlightOverlay` (`show(_:fades:)`).
    - The caret never moves until ↩.
13. **The performance test runs in release.** `LeoPathFuzzyMatcherPerformanceTests` (200,000 paths, budget 150 ms per query) is `.enabled(if: LEO_PERF=1)`, and the gate runs it with `-c release`. The default suite stays fast.

## Verify commands

- **LeoKit:** `swift test --package-path Packages/LeoKit --filter <Suite>`. Also the iOS check (above) and `swiftlint lint --strict` inside `Packages/LeoKit` for steps 1–5.
- **App build** (from `macos/`, in the background): `heavy xcodebuild build-for-testing -project Ghostty.xcodeproj -scheme Ghostty -destination 'platform=macOS,arch=arm64' -packageAuthorizationProvider netrc -skipMacroValidation -derivedDataPath build/DD CODE_SIGNING_ALLOWED=NO CODE_SIGNING_REQUIRED=NO ENABLE_HARDENED_RUNTIME=NO`. Prefix `DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer` if needed, because CI builds with 26.3.
- **App tests:**
  - `LEO_TEST_FILTER=<Suite,…>` through `bash macos/scripts/leo-runtests.sh`, or the group with `--group navigation` (step 0).
  - `-only-testing` is ignored in the host.
- **macOS 26.2:** `HEAVY_IDLE_MIN=0 heavy scripts/tart/leo-tests-262.sh --all`, in the background.
  - **Required for steps 6, 9b and 10**, because they touch overlays, rendering attributes or buffer edits.
  - A filtered run proves nothing.
  - Every direct `processEditing` stays inside `performEditingTransaction`.
- **Lint:** `cd macos && swiftlint lint --strict --quiet`.
- **GUI:**
  - Run the debug app with `LEO_NAV_FIXTURE=<spec>` (step 7). Drive it with `scripts/ide-fixtures/nav-step.sh <step>`.
  - Capture with `peekaboo see --mode window --app studio.blackpaw.leo.macos.debug --bridge-socket "$HOME/Library/Application Support/Peekaboo/bridge.sock" --capture-engine cg`.
  - No keystrokes or clicks: fixture steps call the same command handlers that the keys do.
  - Inspect every image before posting it.
- **Commits:** one per step, on the step's branch. New files under `macos/Sources` and `macos/Tests` need no pbxproj edits.
- **Tests:**
  - No real sleeps. Debounce, elapsed time and refresh timing use injected `sleep: @Sendable (Duration) async throws -> Void` and `now`, as `LeoChangesDependencies` does.
  - Mock only exec (`LeoFakeCommandRunner`) and file access.

## Steps

**0. Test group and synthetic tree.** `implement`, effort low. A TDD exception (glue).
- `leo-runtests.sh` gets a `navigation` group: `^(LeoQuickOpen|LeoSymbolNavigator|LeoSymbolOutline|LeoJumpBar|LeoProjectSearch|LeoSearchNavigator|LeoReplace|LeoEditorPreview|LeoWorkspaceBrowserReveal|LeoNavigationMenu|LeoNavigationFixture)`.
- `scripts/ide-fixtures/make-nav-tree.sh <dir> <count>` builds a git repo with `<count>` files: nested folders, camelCase names and a few multibyte names.
- Verify: the group resolves (empty is fine), and the script makes a 100,000-file tree.

**1. `LeoPathFuzzyMatcher` and `LeoQuickOpenQuery`.** `implement`, effort high (ranking quality). LeoKit `Navigation/`.
- `score(query:path:) -> Match?`, where `Match` holds the score and the matched UTF-16 indices for the name and the folder.
- Bonuses, per the spec: word start, `/` and `.` boundaries, camelCase humps, consecutive runs, name over path.
- `rank(query:paths:recents:limit:) async -> [Ranked]` checks `Task.isCancelled` every 1,024 paths.
- `LeoQuickOpenQuery.parse(_:)` returns `.files(text, line?)` for `name:42`, `.line(42)` for a bare `:42`, and `.symbols(text)` for `@…`.
- First failing tests, in `LeoPathFuzzyMatcherTests`:
  - `exactNameBeatsPrefixBeatsCamelBeatsScattered`;
  - `lettabsFindsLeoEditorTabsFirst` (acceptance 1);
  - `nameMatchBeatsPathOnlyMatch`;
  - `recencyBreaksTies`;
  - `noSubsequenceIsNil`;
  - `deterministicOrder`;
  - `cancelledRankStopsEarly`.
- Also `LeoQuickOpenQueryTests/nameColonLine`, `bareColonLine`, `atSymbol`, `colonWithoutDigitsIsText`, plus the release-only performance test (decision 13).

**2. File-list source and SFTP walk.** `implement`, effort medium. LeoKit.
- `LeoGitWorkspace.listFiles(scope:)` (decision 2).
- `LeoFileTreeWalker`: breadth-first over `LeoFileAccess.list`, capped at 20,000. It skips `.git`, `node_modules`, `.build` and `DerivedData`, and does not follow symlinked directories.
- `LeoFileListSource.load(workspace:files:)` tries git in a repo, then rg, then the walk, and reports which one it used. With the walk, "Modified" tags are off.
- First failing tests:
  - `LeoGitWorkspaceIntegrationTests/listFilesWorkspaceScopeIsCwdRelative` (`LeoTestProcessRunner`, temp repo with a subfolder workspace);
  - `LeoFileListSourceTests/repoUsesGit`, `nonRepoUsesRg`, `noRgFallsBackToWalk`, `walkSkipsHeavyDirsAndCapsAt20000`, `capAt200000SetsTruncated`.

**3. `LeoReplacePlanner` and the glob field.** `implement.hard`, effort high (data integrity). LeoKit.
- `LeoReplacePlanner.plan(text:query:replacement:preserveCase:) -> Result<[LeoReplaceEdit], LeoReplaceError>`. `LeoReplaceEdit` holds the UTF-16 range and the replacement text.
- `canReplace(_ query:) -> Bool` reports ICU compile failure, which shows as "This pattern works for search but not for replace (ICU regex)".
- Preserve case maps all-lower, all-UPPER and Capitalized matches.
- `LeoSearchGlobs.parse(_ field: String) -> [String]` splits on commas, trims, and drops empty entries.
- First failing tests, in `LeoReplacePlannerTests`:
  - `regexCapturesDollar0To9`;
  - `literalModeEscapesMetacharactersInPatternAndReplacement`;
  - `wholeWordAndCaseInsensitive`;
  - `preserveCaseLowerUpperCapitalized`;
  - `adjacentAndOverlappingCandidatesAreNonOverlapping`;
  - `icuCompileFailureDisablesReplace`;
  - `utf16RangesOnMultibyteText`;
  - `crlfLinesKeepEndings`.
- Also `LeoSearchGlobsTests/commaListTrimmed`, `emptyFieldIsNoGlobs`.

**4. Streaming exec and `searchStream`.** `implement.hard`, effort high (process lifecycle).
- Files:
  - `Exec/LeoStreamingCommandRunner.swift` (LeoKit). The default implementation for non-streaming runners yields the buffered stdout once.
  - The `LeoExecProcess` stream path.
  - `LeoLocalCommandRunner`, `LeoSSHCommandRunner` and `LeoLimitedCommandRunner` conformances.
  - `LeoGitWorkspace+SearchStream.swift`.
  - Parser `summary` support.
- Same error mapping as `run`: 127 and 125 on SSH, `.disconnected`, `.timedOut`. The output limit does not apply to streams; the caps do.
- First failing tests:
  - `LeoRipgrepJSONParserTests/summaryReportsSearchedFiles` (existing fixtures; add one with a summary through `capture-rg-fixtures.sh`);
  - `LeoSearchStreamTests` (fake runner with scripted chunks): `publishesPerFileAsChunksArrive`, `stopsAndCancelsAtMatchCap`, `stopsAtFileCap`, `rgMissingInRepoFallsBackToGitGrep`, `rgMissingOutsideRepoThrowsToolMissing`, `invalidRegexSurfacesStderr`, `elapsedFromInjectedClock`;
  - `LeoLocalCommandRunnerTests/streamCancelKillsProcessGroup` and `streamHoldsLimiterPermitUntilEnd`;
  - `LeoSSHCommandRunnerTests/streamMaps127ToToolMissing` (fake ssh).
- Integration: `LeoSearchIntegrationTests/rgAndGitGrepReturnSameMatches` in a temp repo with regex, case and globs (acceptance 3 and 5), skipped where rg is absent.

**5. Symbol details and kinds.** `implement`, effort medium. LeoSyntax and LeoKit.
- `Symbol` gains `nameRange` (UTF-16), `container: String?` (the innermost enclosing non-property definition) and `signature: String` (the declaration's first line, trimmed, at most 120 characters).
- LeoKit `LeoSymbolKind.from(captureKind:)` gives the badge (C/S/E/P/M/F) and the group title (Types, Methods, Functions, Properties, Constants).
- `LeoJumpBar.outline` uses it, so the jump bar and `LeoDiffSymbols` keep working.
- First failing tests:
  - `LeoTreeSitterDocumentTests/symbolsCarryContainerSignatureAndRange` (Python and JS samples);
  - `LeoSymbolKindTests/badgesAndGroups`;
  - existing `LeoJumpBar*` and `LeoDiffSymbols*` stay green.

**6. Editor preview APIs.** `implement.hard`, effort high. **Tart 26.2 required.**
- Files: `LeoEditorTextView` (`scrollPosition`, `restore(_:)`, `preview(line:)`, `clearPreview()`), the `LeoReloadHighlightOverlay` generalisation (`show(_:fades:)`), and `LeoEditorDecorations` (rendering-attribute ranges for the replace preview, cleared on edit). They are exposed through `LeoEditorPaneModel`.
- First failing tests, in `LeoEditorPreviewTests`:
  - `previewScrollsWithoutMovingCaret`;
  - `restoreReturnsExactScrollOrigin`;
  - `previewBandIsOnTargetLineRect` (measured at runtime against the line fragment, not pixels);
  - `decorationsNeverEditStorage` (storage edit count is 0);
  - `decorationsClearOnUserEdit`.
- Existing reload-overlay tests stay green.

**7. Quick Open (03a) and the fixture core.** `implement`, effort high. After steps 1 and 2.
- Files: `macos/Sources/Features/Leo/Navigation/{LeoQuickOpenController, LeoQuickOpenView, LeoQuickOpenFileCache, LeoQuickOpenRowView}.swift`; `LeoWorkspaceBrowserViewController.reveal(path:)`; a ⌘P menu item with validation.
- Behaviour:
  - Title: "<workspace> on <machine> · N files".
  - Bold matches, a dimmed folder, and a "Modified" tag (from `gitBadges` through `LeoGitBadgeKeys`).
  - An empty query shows `tabs.recents`.
  - Footer and actions: ↩ opens, ⌥↩ opens to the side (open question 1), ⌘↩ reveals in Files.
  - `name:42` and `:42` work.
  - The cache follows decision 9. Offline, it shows "cached", and opening a file that isn't open shows "<machine> is offline".
  - A missing file opens to "This file no longer exists" and is dropped from the cache.
  - The truncated list reads "Showing the first 200,000 files".
- Fixture core: `Navigation/Fixture/LeoNavigationFixture.swift` (DEBUG).
  - Env: `LEO_NAV_FIXTURE=<host>:<abs workspace>?row=<agent>&open=<rel>`.
  - Notification: `studio.blackpaw.leo.nav-fixture.step`, object `<seq>|<step>`.
  - Steps: `quickopen`, `query:<text>`, `move:down|up`, `accept|acceptSide|reveal`, `escape`, `machine:off|on`.
  - Step handlers live in a registry so later steps add files instead of editing this one.
  - `scripts/ide-fixtures/nav-step.sh` posts a step.
- First failing tests:
  - `LeoQuickOpenControllerTests` (fake list source and fake tabs): `emptyQueryShowsRecents`, `lettabsOpensLeoEditorTabsAtLine44` (acceptance 1), `bareColonLineGoesToLineInCurrentFile`, `modifiedTagFromBadges`, `offlineUsesCachedAndRefusesUnopened`, `deletedEntryDropsFromCache`, `badgeKeySetChangeRefreshesList`, `newerQueryCancelsOlder`;
  - `LeoWorkspaceBrowserRevealTests/revealExpandsAndSelects`;
  - `LeoNavigationFixtureSpecTests/parsesSpecRejectsRelativePath`.
- Capture: 03a on Dionysus; the 100,000-file tree stays responsive (watched, no beachball).

**8. Go to Symbol (03b).** `implement`, effort high. After steps 5, 6 and 7.
- Files: `Navigation/LeoSymbolNavigator.swift`; a row view shared with `LeoSymbolOutlineViewController`; the ⇧⌘O remap (decision 10); `@` mode inside Quick Open.
- Behaviour:
  - Header: "<file> · tree-sitter".
  - Results are grouped by kind with badge, signature, container and line.
  - ↑↓ calls `preview(line:)`, ↩ jumps, and Esc calls `restore`.
  - ⌫ on an empty `@` query goes back to files.
  - Footer: "This file only".
  - A file with no outline shows "No symbols for <language>" (open question 2).
- Fixture verbs: `symbols`, `query:@…`.
- First failing tests:
  - `LeoSymbolNavigatorTests`: `groupsByKindWithBadges`, `arrowPreviewsWithoutCaretMove`, `escapeRestoresScroll` (acceptance 2), `returnJumpsToLine`, `backspaceOnEmptyAtReturnsToFiles`, `noOutlineShowsMessage`;
  - `LeoNavigationMenuTests/shiftCmdOOpensGoToSymbol`.
- Capture: 03b on a Python or JS file.

**9a. `LeoProjectSearchModel`.** `implement`, effort high. After steps 3 and 4.
- One model per row, using `searchStream`.
- Behaviour:
  - A 250 ms debounce on the injected sleep, and a running search is cancelled when the query changes.
  - The `rg` check runs once per host (cached).
  - Fallback messaging: "Install ripgrep on <machine> to search this folder".
  - Inline regex error, the truncation text, and disabled while offline.
  - A deleted result file is struck through.
  - Footer stats ("Searched N files on <machine> with ripgrep · 0.3 s", or "with git grep").
  - Collapse state.
  - The rg-count Replace All label (decision 5).
- First failing tests, in `LeoProjectSearchModelTests`:
  - `debouncesTypingBy250ms`;
  - `newQueryCancelsRunning`;
  - `rgCheckedOncePerHost`;
  - `fallbackMessageOutsideRepo` (acceptance 5);
  - `invalidRegexInlineNoResults`;
  - `offlineDisablesWithReason`;
  - `truncationMessage`;
  - `footerStatsFromSummary`;
  - `replaceLabelCounts`.

**9b. Search navigator UI (04) and the preview banner.** `implement.hard`, effort high. After steps 6, 7 and 9a. **Tart 26.2 required.**
- Files: `LeoNavigatorMode.search` with its switcher icon; `Navigation/{LeoSearchNavigatorView, LeoSearchResultRow, LeoSearchFieldsView}.swift`; ⇧⌘F; ⌘G/⇧⌘G (decision 10); a `LeoEditorBanner` replace-preview case with "Replace in This File".
- Behaviour:
  - The fields carry `.*`, `Aa`, `W` and `AB`.
  - "9 results in 5 files" with Collapse All.
  - Rows are grouped by file and show the strikethrough plus the replacement.
  - Long lines read "…match at column N".
  - Clicking a row opens at the match and decorates the planner's matches (step 6). The banner reads "Previewing N replacements in this file · nothing is written until you replace".
- Fixture verbs: `search:<query>`, `replace:<text>`, `include:<globs>`, `toggle:regex|case|word|preserve`, `openResult:<n>`.
- First failing tests:
  - `LeoSearchNavigatorTests`: `summaryAndGroupedRows`, `replaceRowShowsStrikeAndReplacement`, `longLineShowsColumnNote`, `clickOpensAtMatchWithBanner`, `bannerCountIsPlannerCount`;
  - `LeoNavigationMenuTests/cmdGStepsResultsOnlyWhenSearchFocused`.
- Capture: 04.

**10. Replace All, Replace in This File, Undo Replace All.** `implement.hard`, effort high (multi-file writes). After step 9b. **Tart 26.2 required.**
- File: `Navigation/LeoReplaceAllCoordinator.swift`.
- Order of work:
  - plan each file, from the buffer if it is open, otherwise from `read` with its version;
  - skip files over 5 MB, read-only documents, lossy paths and deleted files;
  - confirm with the planner's counts;
  - apply: each buffer gets one undoable edit, left dirty; each other file is written with `write(_:to:expecting:)`;
  - list the skipped files ("N files changed since the search and were not modified");
  - show the Undo notice (decision 8).
- Fixture verbs: `replaceAll`, `confirm`, `undoReplaceAll`, `replaceFile`.
- First failing tests, in `LeoReplaceAllTests` (fake access plus real buffers):
  - `changesExactlyPlannerCount` (acceptance 4);
  - `openDirtyBufferEditedUndoablyNotSaved`;
  - `fileChangedBetweenPlanAndWriteSkippedAndListed`;
  - `over5MBAndReadOnlySkipped`;
  - `undoRestoresOnlyFilesStillAtWrittenVersion`;
  - `undoBufferOnlyIfTopOfStack`;
  - `offlineDisabled`.
- Integration, against a temp folder through the local runner and local file access: `LeoReplaceIntegrationTests/searchThenReplaceSkipsFileModifiedBetween`.

**11. Docs.** `implement`, effort low, during the gate's review rounds. Update the spec's names to `LeoPathFuzzyMatcher`, `listFiles(scope:)`, `LeoStreamingCommandRunner`/`searchStream`, the ⇧⌘O remap, and the `LEO_NAV_FIXTURE` usage.

## Parallelism

- **From main at once,** sized to Leo's dispatch cap. Priority order: 4, 6, 1, 3, 2, 5, 0.
  - Steps 1, 2, 3 and 5 are separate LeoKit files.
  - Step 4 touches exec plus `LeoGitWorkspace`. Step 2 also touches `LeoGitWorkspace` (`listFiles`), so whichever lands second rebases. The conflict surface is one method.
  - Step 6 is app editor code.
- **Then:** step 7 (after 1 and 2) and step 9a (after 3 and 4), in parallel.
- **Then:** step 8 (after 5, 6 and 7) and step 9b (after 6, 7 and 9a), in parallel. They add fixture verbs in separate files.
- **Then:** step 10 (after 9b), with step 11 alongside the gate.
- All steps merge into `feat/ide-navigation` after review. Tart runs for steps 6, 9b and 10 queue through `heavy`, with at most 2 VMs.

## Integration gate (step 12)

The orchestrator runs it. Fix rounds go to `implement`, effort medium.

1. Check the load. Then run:
   - the full `swift test --package-path Packages/LeoKit`;
   - `LEO_PERF=1 swift test -c release --filter LeoPathFuzzyMatcherPerformance`;
   - the iOS check;
   - `heavy bash macos/scripts/leo-runtests.sh`;
   - both swiftlints;
   - `HEAVY_IDLE_MIN=0 heavy scripts/tart/leo-tests-262.sh --all`.
2. Reviews:
   - `review.concurrency` over steps 4 and 10 (process kill and cancel, the limiter permit, multi-file writes and undo);
   - `review.security` over steps 3, 4 and 10 (argv and globs from user input, paths from rg output into writes);
   - `review` over the rest.
   - Bar: fix P0/P1 and anything a real user can hit. That means a wrong file written, a count mismatch between preview and Replace All, a dirty buffer saved, a skipped-file report that is wrong, a beachball on a large tree, or a stuck rg process. Record the rest as accepted risks.
3. GUI on Dionysus with the fixture: 03a, 03b, 04 and the replace banner, each compared with its mockup. Quick Open on the 100,000-file tree (`make-nav-tree.sh`).
4. **Parity check:** for three queries (regex, case, globs), compare the result set with `rg` run by hand on Dionysus (acceptance 3). Repeat with rg hidden from PATH in a repo (git grep), and outside a repo (message) (acceptance 5).
5. **Replace round trip:** search → replace → confirm → modify one file behind Leo's back between planning and writing (fixture pause) → expect it skipped and listed → Undo Replace All restores only the files Leo wrote (acceptance 4).
6. Map acceptance criteria 1–5 to tests and captures in the integration merge commit message and the spec's "Decisions made during build" (leoterm never uses PRs):
   - 1: step 7;
   - 2: step 8;
   - 3: steps 4 and 9a, plus the parity check;
   - 4: step 10, plus the round trip;
   - 5: steps 4 and 9a.
7. Manual checks handed to Evan: real typing speed in Quick Open on a remote host, VoiceOver on result rows, and keys while the terminal is focused versus the editor.

## Risks

- **R1. Streaming in exec.** A new code path in `LeoExecProcess` could leak processes or permits. Step 4's cancel and permit tests, plus `review.concurrency`, cover it.
- **R2. TextKit on 26.2.** Rendering-attribute decorations and the preview band sit right next to the earlier 26.2 hang. Only the full Tart run counts.
- **R3. Regex dialects.** rg (Rust) and ICU disagree on some patterns. Counts come from the planner by design (decision 5). A pattern can therefore find results that the planner replaces differently; the sheet shows the truth.
- **R4. Key collisions.** ⇧⌘F and ⌘G overlap Ghostty's defaults. Focus decides which one fires (decision 10); Evan verifies by hand.
- **R5. SFTP walk cost.** The 20,000-entry walk on a slow link is bounded but slow on first open. It runs once per row and is then cached.
- **R6. Matcher speed in debug builds.** The budget is checked only in release (decision 13). Debug runs may feel slower on 200,000 paths.

## Open questions

1. **What does "Open to the Side" (⌥↩) do?** The editor has no split or second group today. *Recommend:* for this step, open the file in a background tab (`.background` mode) so the current file stays in view. Record a real editor split as a follow-up; building one is beyond this spec.
2. **Go to Symbol for languages without tree-sitter tags.** Only Python and JavaScript ship `tags.scm`, and Swift has no grammar at all, while the mockup shows a Swift file. *Recommend:* show "No symbols for <language>" for those files, capture 03b on a Python or JS file, and put Swift and TypeScript tags on the backlog as an engine follow-up.
3. **Ghost replacement text in the editor.** The 04 mockup shows the replacement drawn inline after the struck-through match; the spec asks only for the banner. *Recommend:* ship strike-styled matches plus the banner, and defer inline ghost text. Drawing it means projection-style layout, which carries 26.2 risk for a preview-only effect.
4. **⇧⌘O conflict.** "Open File in Editor…" holds ⇧⌘O today. *Recommend:* the spec's binding wins, and the old item keeps its menu entry with no shortcut, since Quick Open supersedes it.

## Orchestrator decisions (2026-12-07)

The plan is approved against the spec, with two corrections to "What main already has". Where the plan text above disagrees with this section, this section wins.

1. **Editor groups already exist.** `LeoEditorTabs` has neighbour groups (`LeoEditorTabs.swift:84`, "a group beside this one", engine spec), and `LeoRowPanes` / `LeoEditorTabsViewController` already have open-beside wiring.
   - Open question 1 is therefore settled: ⌥↩ "Open to the Side" opens the file in the neighbour editor group, through the existing group API, and creates a group beside the current one if there is none.
   - Step 7 adds the test `optionReturnOpensInNeighbourGroup` (acceptance 1).
2. **Swift has a grammar.** LeoSyntax registers Swift, Zig, Go, Python, JavaScript, TypeScript, JSON, Markdown, Shell, YAML, TOML and C (`LeoTreeSitterLanguages.swift:20`). Swift and TypeScript come in as package dependencies, not vendored. What is missing is outline (tags) queries.
   - Open question 2 is therefore settled: step 5 loads upstream `tags.scm` from each grammar's resource bundle where one ships.
   - Where it doesn't ship, step 5 adds outline queries, in this order: **Swift (required)**, then TypeScript, Go and Zig. Swift covers class, struct, enum, protocol, extension, actor, func, init, subscript, var/let properties and enum cases.
   - Languages with no outline query show "No symbols for <language>".
   - Step 5 becomes `implement`, effort high. Its first failing tests add `LeoTreeSitterDocumentTests/swiftSymbolsCarryKindContainerSignature`.
   - Capture 03b on a Swift file, as the mockup shows.
3. **Open question 3:** as recommended. The editor shows strike-styled matches plus the banner, and inline ghost replacement text is deferred and recorded as a follow-up. The navigator rows still show the strikethrough followed by the replacement (spec line 26).
4. **Open question 4:** as recommended. ⇧⌘O becomes Go to Symbol, and "Open File in Editor…" keeps its menu item with no shortcut.

Process rules for every step:
- Never push, open PRs or create issues.
- Commit per step on the step's branch and report the hashes.
- The orchestrator merges into `feat/ide-navigation`.
- macOS 26.2 Tart runs: at most 2 VMs per host.
