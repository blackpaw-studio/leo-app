# Leo IDE — Navigation: Quick Open, Go to Symbol, Project Search

Date: 2026-12-05 · Status: approved by Evan 2026-12-05 · Platform call: **Mac only for UI.** The fuzzy matcher, file-list and search command builders, rg/git-grep parsers and the replace planner are in LeoKit. Part of [`2026-12-05-ide-overview.md`](2026-12-05-ide-overview.md).

## Goal

Get to any file, symbol or string in the agent's workspace from the keyboard, as fast on a remote Machine as locally, and rename a string across the project safely.

## Scope

Quick Open (⌘P) with `:line` and `@symbol` modes; Go to Symbol (⇧⌘O) for the current file ("Open File in Editor…" keeps its menu item with no shortcut); the jump bar's symbol outline (engine spec); project search (⇧⌘F) with regex, case, whole word, include/exclude globs, and replace with preview.

## Non-goals

Workspace-wide symbol search (needs LSP), go to definition, references, search history across sessions, searching outside the agent's workspace, searching ignored files (a toggle is a follow-up).

## UX

- **03a-quick-open.** A centered panel over the editor, titled "<workspace> on <machine> · N files". Results are fuzzy-matched by name, then path, with matched characters bold, the folder dimmed, and a "Modified" tag for files with git changes. With an empty query, the list shows recently opened files. Footer: ↩ Open · ⌥↩ Open to the Side (the neighbouring editor group) · ⌘↩ Reveal in Files (both do nothing in `@` mode) · `:line` · `@symbol`.
  - `name:42` opens at line 42. A bare `:42` goes to line 42 in the current file.
- **03b-go-to-symbol.** ⇧⌘O, or `@` typed in Quick Open, shows "<file> · tree-sitter" with symbols grouped by kind (Methods, Properties, Types…), each with its kind badge (C/S/E/P/M/F), signature, container and line.
  - ↑↓ previews the line in the editor (scroll and highlight, without moving the caret); ↩ jumps; Esc restores the previous scroll.
  - ⌫ on an empty `@` query returns to files. The footer states "This file only".
- **04-project-search.** The navigator's Search mode.
  - Fields: query, with `.*` / `Aa` / `W`; replace, with a "Preserve case" toggle (`AB`); include globs ("macos/**, docs/**"); and Exclude.
  - Summary: "9 results in 5 files" with Collapse All. Results are grouped by file (name, folder, count) with line numbers and the match highlighted. When replace has text, each line shows the struck match followed by the replacement. Replace and Replace All stay disabled while the Replace field is empty ("Type a replacement to replace matches").
  - Footer: "Replace All · 9 in 5 Files" and "Searched 1,284 files on Dionysus with ripgrep · 0.3 s".
  - Clicking a result opens the file at the match. That editor shows a banner, "Previewing 3 replacements in this file · nothing is written until you replace", with "Replace in This File", which has no confirmation sheet; one ⌘Z undoes it.

## Architecture

### LeoKit (`Packages/LeoKit/Sources/LeoKit/Navigation/`)

- `LeoFileListCommand` (`listFiles(scope: .workspace)`): in order of preference,
  1. `git ls-files -co --exclude-standard -z` (repo);
  2. `rg --files --hidden -g '!.git'` (any folder);
  3. a `LeoFileAccess` breadth-first walk, stopping at 20,000 entries, that skips `.git`, `node_modules`, `.build` and `DerivedData`.

  All are capped at 200,000 paths; past that, "Showing the first 200,000 files".
- `LeoPathFuzzyMatcher`, with `LeoQuickOpenQuery` and `LeoPathScorer` beside it (the Sidebar's `LeoFuzzyMatcher` in the app is separate): subsequence scoring with bonuses for word starts, `/` and `.` boundaries, camelCase humps, consecutive runs, and name-over-path matches, plus a recency boost from the row's recent files. Pure and deterministic. It scores 200,000 paths per keystroke on a background task, and a newer query cancels an older one.
- `LeoSearchQuery`: pattern, isRegex, matchCase, wholeWord, include globs, exclude globs, and maxResults (10,000 matches / 2,000 files).
- `LeoSearchCommand.ripgrep(query)` → `rg --json --line-number --column --max-columns 400 --max-filesize 5M [-F] [-i] [-w] [-g <glob>]… [-g !<glob>]… -e <pattern> -- .`. Fallback `LeoSearchCommand.gitGrep(query)` → `git grep -n --column -z -I [-F|-E] [-i] [-w] -e <pattern> -- <pathspecs>`.
- `LeoRipgrepJSONParser` / `LeoGitGrepParser` → `[LeoSearchFileResult]` (path, matches with line, UTF-16 column ranges and line text). Both stream: results publish per file as output arrives, through `LeoStreamingCommandRunner` and `searchStream`, whose events are `LeoCommandOutput` (`.stdout` / `.exit`).
- `LeoReplacePlanner`: given a file's current text, the query and the replacement, it produces `[LeoReplaceEdit]` using `NSRegularExpression` (literal mode when `.*` is off; `$0`–`$9` in the replacement, with regex-mode escapes as in the decisions below; Preserve case maps all-lower, all-upper and capitalized matches). **The planner, not rg, decides what is replaced.** The two regex dialects differ, so preview counts and the Replace All count come from the planner run on the real file content. If the pattern doesn't compile in ICU, replace is disabled with "This pattern works for search but not for replace (ICU regex)".

### App (`macos/Sources/Features/Leo/Navigation/`, new)

- `LeoQuickOpenController`: an `NSPanel`-style overlay attached to the editor column. It fetches the file list through `LeoGitWorkspace` on first open per row, keeps it cached, and refreshes it in the background on each open and after a Changes refresh adds or deletes files.
- `LeoSymbolNavigator`: reads `LeoTreeSitterDocument.symbols()` (engine spec). It shares its row view with the jump bar outline popover.
- `LeoProjectSearchModel` (one per row; lives in LeoKit as a `@MainActor ObservableObject` so iOS can use it later): runs the search through the row's `LeoCommandRunner` in the workspace folder; checks for `rg` once per host (`.toolMissing("rg")` → falls back to git grep in a repo, else shows "Install ripgrep on <machine> to search this folder"); debounces typing by 250 ms; cancels a running search when the query changes.
- **Replace All:**
  1. For each file with results, run the planner on the current content. An open document uses its buffer; an unopened file is read through `LeoFileAccess`.
  2. Show "Planning N of M files…" (cancellable) while planning, then a confirmation listing the file count and replacement count. Replace All is off when results hit a cap or the search was interrupted.
  3. Apply. Open documents get one undoable edit in the buffer, left unsaved and marked dirty. Unopened files are written with `write(_:to:expecting:)` against the version just read.
  4. A file that changed since it was read is skipped and listed: "2 files changed since the search and were not modified".
  5. An "Undo Replace All" notice restores the written files whose version is still the one Leo wrote, and reports the others.

### Existing types changed

`LeoWorkspaceBrowserViewController` (Search mode), `LeoEditorTabs` / `LeoEditorPaneModel` (open at line and column, preview-highlight API), `LeoMenuCommands` (⌘P, ⇧⌘O (Go to Symbol), ⇧⌘F, ⌘G/⇧⌘G in search results), `LeoEditorBannerView` (replace preview banner).

## Error and edge cases

| Case | Behavior |
|---|---|
| Remote disconnect | Quick Open uses the cached list, labelled "cached"; opening a file not already open shows "<machine> is offline". Search and Replace are disabled with the same reason. Go to Symbol works (local parse). |
| Huge workspace | Caps above. Search stops at 10,000 matches with "Showing the first 10,000 matches, refine the search", and ends marked truncated past 64 MiB of streamed output. |
| Huge or binary files | rg skips binaries and files over 5 MB; git grep uses `-I`. Replace never touches a file over 5 MB or a read-only document. |
| Non-git folder | rg for both list and search; no "Modified" tags. Without rg: Quick Open uses the SFTP walk, and search is unavailable. |
| Detached HEAD / no merge-base | Irrelevant here, except that "Modified" tags come from the same status poll as Changes. |
| File deleted under you | A Quick Open entry that no longer exists opens to "This file no longer exists" and drops from the cache. A search result for a deleted file is struck through and skipped by Replace. |
| Invalid regex | Inline error under the field (rg's message); no search is run. A bad glob is reported at its Include or Exclude field. |
| Long lines | Matches past column 400 show as "…match at column N". |

## Testing

- **TDD (LeoKit):**
  - `LeoPathFuzzyMatcher` ranking cases (exact name > prefix > camelCase > scattered; recency tie-break) and a 200,000-path benchmark kept as a performance test with a generous budget;
  - command builders (flag combinations, globs, a pattern starting with `-` stays after `-e`);
  - parsers on captured rg 14 JSON and git grep `-z` output, including UTF-8 multibyte columns;
  - `LeoReplacePlanner` (captures, Preserve case, literal mode with regex metacharacters, overlapping matches, ICU compile failure).
- **Integration:** search and replace in a temp folder through the test `Process` runner; replace skips a file modified between plan and write.
- **GUI captures:** 03a, 03b, 04 on Dionysus, driven by the debug-only `LEO_NAV_FIXTURE` through the `studio.blackpaw.leo.nav-fixture.step` notification and `scripts/ide-fixtures/nav-step.sh`; Quick Open on a 100,000-file synthetic tree stays responsive (observed, no beachball).

## Decisions made during build

- **Counts are occurrences everywhere:** the results header, Replace All button, preview banner and confirmation sheet all count occurrences (as VS Code does); rows stay one per line. The rg parser keeps an exact per-line count apart from its display-capped ranges, and git grep counts its `-o` records per line.
- **Quick Open ranking:** a match in the file name always ranks above a folder-only match. This is strict tiering, as VS Code ranks label matches, not a blended score. Only the 10 most recent files get a boost.
- **Matcher perf test:** release build with `LEO_PERF=1`, 200k paths, 150 ms budget. It warms up first, then asserts the median of 5 runs.
- **File list:**
  - It streams and stops at 200,001 entries, returning 200,000 marked truncated.
  - The SFTP walk stops at 20,000.
  - Paths that git lists once per conflict stage are deduped, and the cap counts unique paths.
- **Search output:**
  - Streamed output has a 64 MiB ceiling. Past it, the search ends marked truncated rather than failing.
  - git grep lines are cut at 400 bytes, matching rg's `--max-columns`.
- **Cancelling a remote search kills the remote command too.** This covers streamed commands with no stdin data (search). File writes and buffered commands keep the old wrapper.
- **Replace templates in regex mode follow VS Code:**
  - `\\` → `\`, `\$` → `$`, `\n` and `\t` become newline and tab, and any other `\x` keeps its backslash.
  - `$$` → `$`.
  - Literal mode is verbatim.
  - Planning can be cancelled, including inside a catastrophic regex.
- **When Replace is unavailable:**
  - Replace All is off when results hit a cap or the search was interrupted, and the UI shows why. Replace in This File stays available.
  - An empty Replace field disables both Replace buttons, with the reason "Type a replacement to replace matches". There is no blind delete without a preview.
- **Search errors:** a bad glob is reported at its Include or Exclude field, not as an invalid pattern. Errors read as sentences, and an interrupted remote search says "Search was interrupted".
- **Replace preview strikes:** drawn by an overlay above the text, because TextKit 2 rendering attributes don't draw strikethrough. The overlay never edits storage.
- **Result rows:** the text before the match shrinks with the row width, so the match and the start of the replacement stay visible.
- **Opening results:** when results are opened in quick succession, the latest open wins. A superseded open gets no tab, selection or reveal.
- **Symbols:**
  - Swift, Zig and Go use Leo's own outline queries. TypeScript extends the JavaScript tags. Python and JavaScript use the upstream tags.
  - A function directly inside a type is a method.
  - Signatures skip attribute-only lines.
  - Go to Symbol waits for a grammar that is still loading, and says when a file is too large for symbols.
- **Quick Open keys:** ⌥↩ opens in the neighbouring editor group. ⌘↩ reveals in Files. Both do nothing in `@` mode.
- **Quick Open panel:** it dismisses on focus loss or an outside click. Pressing ⌘P while it is open keeps it open.
- **Replace in This File:** no confirmation sheet; one ⌘Z undoes it.
- **Undo Replace All:**
  - It restores only files still at the version Leo wrote.
  - It undoes a buffer only if Leo's edit is on top of its undo stack.
  - It is refused while offline and stays on offer.
  - Dismissing the notice drops it.
- **Replace All planning:** it shows "Planning N of M files…", can be cancelled, and reads a few files in parallel.
- **Replace All guards:**
  - It writes only the search and replacement on screen. If either changes while it plans, planning is cancelled and nothing is written.
  - Plans stop past a 256 MB text budget, with "Too much text to replace at once. Narrow the search."
  - Replace in This File touches only a current result inside the workspace.
- **⇧⌘F is a fixed shortcut:** it beats Ghostty's `end_search` binding in a focused terminal, following the ⌘, design from B-397. Hide Find Bar has no shortcut; Esc closes both find bars.
- **Cap messages** name the cap that stopped the search: 10,000 matching lines or 2,000 files.
- **Byte-exact names:** containment and the open-document match compare path bytes, so names that differ only by NFC/NFD on a remote host stay distinct.

## Accepted risks

- **File versions** are modification time plus size, so an agent rewrite to the same size within the same second (SFTP whole seconds) is not detected.
- **Write path:** a symlink swapped in between the containment check and the write.
- **Before macOS 15**, "Leo's edit is on top of the undo stack" is judged by the step name plus the resulting text.
- **Results after Replace All** aren't refreshed. A follow-up will re-run the search.
- **Quitting mid-apply** loses the undo; written files stay written and buffers stay dirty.
- **Unicode in Quick Open:** NFC versus NFD names, and the Kelvin sign, `İ` and `ς`, don't match their other forms.
- **Preview band:** it is tied to a line number and isn't cleared by an edit or reload during a preview.
- **Zig outline:** local types inside function bodies show in the outline.
- **Go outline:** methods have no container.
- **Not in the outline:** Swift operator funcs and TypeScript class fields.
- **Fixture notifications** reach every debug Leo started with `LEO_NAV_FIXTURE`. A follow-up will add a per-run token.
- **Quick Open listing:** files deleted only in the working tree still appear. A follow-up will hide entries with a `.deleted` badge.
- **rg is never rechecked inside a repo**, because git grep answers quietly.
- **git grep regex dialect:** `-E` is POSIX ERE, so on git builds without GNU extensions `\s` and `\w` match nothing. A follow-up will prefer `-P` where git supports it.
- **git grep searches tracked dotfiles** that rg skips by default.
- **Local folder listings** read the whole folder before the walk budget trims it. The remote walk stops reading at the budget.
- **Deadlines are cooperative:** the 20 ms row-preview deadline and planning cancellation can't interrupt a regex compile or a single JSON record decode.
- **Replace All budget** can run over by up to the four files planned in parallel, and doesn't count text copied from open buffers.
- **Fixed shortcuts** (⌘, ⇧⌘F, ⌃Tab) win over a user's terminal binding on the same key, and match the physical key on non-QWERTY layouts.
- **Quick Open double-click** in the one main-queue turn between a model change and the table sync can open the neighbouring row.
- **Hide Find Bar** doesn't show a rebound `end_search` key.

## Acceptance criteria

1. ⌘P finds `LeoEditorTabs.swift` from "letabs", opens it with ↩ and to the side with ⌥↩; `:44` lands on line 44.
2. ⇧⌘O lists the current file's symbols from tree-sitter; arrowing previews, and Esc restores the scroll position.
3. ⇧⌘F with regex, case and globs returns the same matches as running `rg` on the host by hand.
4. Replace All changes exactly the planner's preview count, leaves open dirty buffers unsaved, skips files changed in between, and Undo Replace All restores the files it wrote.
5. Without rg on the host, search falls back to git grep in a repo and explains itself elsewhere.

### Acceptance mapping

1. Step 7 (Quick Open panel and keys), checked by capture 03a on a 100k-file tree and by the Quick Open key and matcher suites. The gate fixed a row-index crash when the query changes.
2. Step 8 (Go to Symbol), checked by capture 03b and the symbol and outline suites.
3. Steps 4 and 9a, plus the gate's parity run: regex, case-sensitive and include/exclude glob searches matched a hand-run `rg` exactly on a 44-file repo.
4. Step 10, plus the gate's round trip: Replace All wrote 23 files, skipped one changed after the search, and Undo restored the 23 exactly.
5. Steps 4 and 9a. The git grep fallback argv was checked by hand; the message outside a repo is covered by `fallbackMessageOutsideRepo`.

## Open questions

None for Evan. Closed during build:

- ⇧⌘O: it is Go to Symbol; "Open File in Editor…" keeps its menu item with no shortcut.
