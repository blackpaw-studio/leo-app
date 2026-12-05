# Leo IDE — Navigation: Quick Open, Go to Symbol, Project Search

Date: 2026-12-05 · Status: approved by Evan 2026-12-05 · Platform call: **Mac only for UI.** The fuzzy matcher, file-list and search command builders, rg/git-grep parsers and the replace planner are in LeoKit. Part of [`2026-12-05-ide-overview.md`](2026-12-05-ide-overview.md).

## Goal

Get to any file, symbol or string in the agent's workspace from the keyboard, as fast on a remote Machine as locally, and rename a string across the project safely.

## Scope

Quick Open (⌘P) with `:line` and `@symbol` modes; Go to Symbol (⇧⌘O) for the current file; the jump bar's symbol outline (engine spec); project search (⇧⌘F) with regex, case, whole word, include/exclude globs, and replace with preview.

## Non-goals

Workspace-wide symbol search (needs LSP), go to definition, references, search history across sessions, searching outside the agent's workspace, searching ignored files (a toggle is a follow-up).

## UX

- **03a-quick-open.** A centered panel over the editor, titled "<workspace> on <machine> · N files". Results are fuzzy-matched by name, then path, with matched characters bold, the folder dimmed, and a "Modified" tag for files with git changes. With an empty query, the list shows recently opened files. Footer: ↩ Open · ⌥↩ Open to the Side · ⌘↩ Reveal in Files · `:line` · `@symbol`.
  - `name:42` opens at line 42. A bare `:42` goes to line 42 in the current file.
- **03b-go-to-symbol.** ⇧⌘O, or `@` typed in Quick Open, shows "<file> · tree-sitter" with symbols grouped by kind (Methods, Properties, Types…), each with its kind badge (C/S/E/P/M/F), signature, container and line.
  - ↑↓ previews the line in the editor (scroll and highlight, without moving the caret); ↩ jumps; Esc restores the previous scroll.
  - ⌫ on an empty `@` query returns to files. The footer states "This file only".
- **04-project-search.** The navigator's Search mode.
  - Fields: query, with `.*` / `Aa` / `W`; replace, with a "Preserve case" toggle (`AB`); include globs ("macos/**, docs/**"); and Exclude.
  - Summary: "9 results in 5 files" with Collapse All. Results are grouped by file (name, folder, count) with line numbers and the match highlighted. When replace has text, each line shows the strikethrough match followed by the replacement.
  - Footer: "Replace All · 9 in 5 Files" and "Searched 1,284 files on Dionysus with ripgrep · 0.3 s".
  - Clicking a result opens the file at the match. That editor shows a banner, "Previewing 3 replacements in this file · nothing is written until you replace", with "Replace in This File".

## Architecture

### LeoKit (`Packages/LeoKit/Sources/LeoKit/Navigation/`)

- `LeoFileListCommand`: in order of preference,
  1. `git ls-files -co --exclude-standard -z` (repo);
  2. `rg --files --hidden -g '!.git'` (any folder);
  3. a `LeoFileAccess` breadth-first walk, capped at 20,000 entries, that skips `.git`, `node_modules`, `.build` and `DerivedData`.

  All are capped at 200,000 paths; past that, "Showing the first 200,000 files".
- `LeoFuzzyMatcher`: subsequence scoring with bonuses for word starts, `/` and `.` boundaries, camelCase humps, consecutive runs, and name-over-path matches, plus a recency boost from the row's recent files. Pure and deterministic. It scores 200,000 paths per keystroke on a background task, and a newer query cancels an older one.
- `LeoSearchQuery`: pattern, isRegex, matchCase, wholeWord, include globs, exclude globs, and maxResults (10,000 matches / 2,000 files).
- `LeoSearchCommand.ripgrep(query)` → `rg --json --line-number --column --max-columns 400 --max-filesize 5M [-F] [-i] [-w] [-g <glob>]… [-g !<glob>]… -e <pattern> -- .`. Fallback `LeoSearchCommand.gitGrep(query)` → `git grep -n --column -z -I [-F|-E] [-i] [-w] -e <pattern> -- <pathspecs>`.
- `LeoRipgrepJSONParser` / `LeoGitGrepParser` → `[LeoSearchFileResult]` (path, matches with line, UTF-16 column ranges and line text). Both stream: results publish per file as output arrives.
- `LeoReplacePlanner`: given a file's current text, the query and the replacement, it produces `[LeoReplaceEdit]` using `NSRegularExpression` (literal mode when `.*` is off; `$0`–`$9` in the replacement; Preserve case maps all-lower, all-upper and capitalized matches). **The planner, not rg, decides what is replaced.** The two regex dialects differ, so preview counts and the Replace All count come from the planner run on the real file content. If the pattern doesn't compile in ICU, replace is disabled with "This pattern works for search but not for replace (ICU regex)".

### App (`macos/Sources/Features/Leo/Navigation/`, new)

- `LeoQuickOpenController`: an `NSPanel`-style overlay attached to the editor column. It fetches the file list through `LeoGitWorkspace` on first open per row, keeps it cached, and refreshes it in the background on each open and after a Changes refresh adds or deletes files.
- `LeoSymbolNavigator`: reads `LeoTreeSitterDocument.symbols()` (engine spec). It shares its row view with the jump bar outline popover.
- `LeoProjectSearchModel` (one per row): runs the search through the row's `LeoCommandRunner` in the workspace folder; checks for `rg` once per host (`.toolMissing("rg")` → falls back to git grep in a repo, else shows "Install ripgrep on <machine> to search this folder"); debounces typing by 250 ms; cancels a running search when the query changes.
- **Replace All:**
  1. For each file with results, run the planner on the current content. An open document uses its buffer; an unopened file is read through `LeoFileAccess`.
  2. Show a confirmation listing the file count and replacement count.
  3. Apply. Open documents get one undoable edit in the buffer, left unsaved and marked dirty. Unopened files are written with `write(_:to:expecting:)` against the version just read.
  4. A file that changed since it was read is skipped and listed: "2 files changed since the search and were not modified".
  5. An "Undo Replace All" notice restores the written files whose version is still the one Leo wrote, and reports the others.

### Existing types changed

`LeoWorkspaceBrowserViewController` (Search mode), `LeoEditorTabs` / `LeoEditorPaneModel` (open at line and column, preview-highlight API), `LeoMenuCommands` (⌘P, ⇧⌘O, ⇧⌘F, ⌘G/⇧⌘G in search results), `LeoEditorBannerView` (replace preview banner).

## Error and edge cases

| Case | Behavior |
|---|---|
| Remote disconnect | Quick Open uses the cached list, labelled "cached"; opening a file not already open shows "<machine> is offline". Search and Replace are disabled with the same reason. Go to Symbol works (local parse). |
| Huge workspace | Caps above. Search stops at 10,000 matches with "Showing the first 10,000 matches, refine the search". |
| Huge or binary files | rg skips binaries and files over 5 MB; git grep uses `-I`. Replace never touches a file over 5 MB or a read-only document. |
| Non-git folder | rg for both list and search; no "Modified" tags. Without rg: Quick Open uses the SFTP walk, and search is unavailable. |
| Detached HEAD / no merge-base | Irrelevant here, except that "Modified" tags come from the same status poll as Changes. |
| File deleted under you | A Quick Open entry that no longer exists opens to "This file no longer exists" and drops from the cache. A search result for a deleted file is struck through and skipped by Replace. |
| Invalid regex | Inline error under the field (rg's message); no search is run. |
| Long lines | Matches past column 400 show as "…match at column N". |

## Testing

- **TDD (LeoKit):**
  - `LeoFuzzyMatcher` ranking cases (exact name > prefix > camelCase > scattered; recency tie-break) and a 200,000-path benchmark kept as a performance test with a generous budget;
  - command builders (flag combinations, globs, a pattern starting with `-` stays after `-e`);
  - parsers on captured rg 14 JSON and git grep `-z` output, including UTF-8 multibyte columns;
  - `LeoReplacePlanner` (captures, Preserve case, literal mode with regex metacharacters, overlapping matches, ICU compile failure).
- **Integration:** search and replace in a temp folder through the test `Process` runner; replace skips a file modified between plan and write.
- **GUI captures:** 03a, 03b, 04 on Dionysus; Quick Open on a 100,000-file synthetic tree stays responsive (observed, no beachball).

## Acceptance criteria

1. ⌘P finds `LeoEditorTabs.swift` from "letabs", opens it with ↩ and to the side with ⌥↩; `:44` lands on line 44.
2. ⇧⌘O lists the current file's symbols from tree-sitter; arrowing previews, and Esc restores the scroll position.
3. ⇧⌘F with regex, case and globs returns the same matches as running `rg` on the host by hand.
4. Replace All changes exactly the planner's preview count, leaves open dirty buffers unsaved, skips files changed in between, and Undo Replace All restores the files it wrote.
5. Without rg on the host, search falls back to git grep in a repo and explains itself elsewhere.

## Open questions

None for Evan.
