# Leo IDE — Changes Review and Light Git

Date: 2026-12-05 · Status: approved by Evan 2026-12-05 · Platform call: **Mac only for UI.** The scope/diff model, hunk classification, patch building, review comments and message formatting are in LeoKit, so a later iOS review surface reuses them. Part of [`2026-12-05-ide-overview.md`](2026-12-05-ide-overview.md); renders with the engine in [`2026-12-05-ide-editor-engine.md`](2026-12-05-ide-editor-engine.md).

## Goal

Review what an agent changed as carefully as a pull request, fix things in place, and send one batched review back to the agent. Then stage and commit without leaving Leo.

## Scope

- Changes navigator mode and the pinned **Changes** tab.
- Scopes: All changes (default), Uncommitted, one commit. The scope menu shows Last turn disabled, labelled "Later phase".
- Side-by-side and inline diff views, editing in the diff, per-hunk actions, per-file Viewed.
- Line comments, an overall note, drafts, and Send Review.
- Light git in the Uncommitted scope: stage and unstage (file and hunk), commit, discard.

## Non-goals

Last turn (later phase), push/pull/fetch, branches, amend, stash, line-level staging (hunk is the smallest unit), conflict resolution of git merges, blame view, comments on unchanged lines outside a hunk, reviewing other people's PRs.

## UX

- **05a-changes-review.** Navigator in Changes mode, with the scope card ("All changes · main…feat/reopen-tab + uncommitted"), a summary ("6 files +142 −37 · 2 of 6 viewed"), and one row per file. Each row has a Viewed circle, file name, folder, comment count, an orange dot when the file has uncommitted edits, `+/−` counts, and a status letter (A/M/D/R). The footer reads "N files have uncommitted edits · Commit…", and Commit… switches to the Uncommitted scope.
  - The tab bar's first tab is **Changes N**, pinned (it can't be closed or dragged after other tabs). The toolbar's **Changes +142 −37** button opens it.
  - The file header has the path, `+/−`, an "Edited by you · unsaved" chip when the buffer is dirty, Side by Side | Inline, previous and next hunk, **Viewed**, and Open in Editor.
  - Each hunk header shows `@@` ranges, the enclosing symbol, and an origin chip: **Committed · <sha>** or **Uncommitted**. Actions: committed hunks get Revert and Comment; uncommitted hunks get Revert, Stage and Comment. Stage here is a shortcut; the commit form exists only in the Uncommitted scope. In the one-commit scope, hunks offer only Comment. "Show N unchanged lines" rows expand collapsed context in place.
  - A comment box opens below the line ("Comment on line 36 · to leo-app", Cancel, Add to Review ⌘↩). Added comments show as **PENDING** with Edit · Delete.
  - The floating review bar reads "N comments + M draft", with "Add an overall note for <agent>…", Discard, and **Send Review to <agent> ⌘↩**.
- **05b-changes-inline-scope.** The Inline view, and the scope menu:
  - Compare: All changes ("Branch vs <base>, plus uncommitted · N files"), Uncommitted ("Staged and unstaged · N files"), Commit ▸ (commits in `merge-base..HEAD`, newest first, with subject, short SHA, author and age), and Last turn (disabled, "LATER PHASE").
  - Two toggles: Hide Whitespace Changes, and Collapse Unchanged Lines (on by default).
- **07-git-commit-light.** The Uncommitted scope, in light mode.
  - Rows have tri-state checkboxes (staged / partly staged / unstaged), with "2 of 3 hunks staged" under a partly staged file, and Stage All.
  - The selected row shows Open and Discard buttons. The commit form has a summary field, an optional description, a "Commits N files and M hunks to <branch>" line, and **Commit**.
  - Hunk headers show **Staged** / **Unstaged** / **Partly staged** chips, with Revert, Stage (or Unstage) and Comment. Viewed and Comment work here as in every other scope (Evan, 2026-12-05): agents often leave work uncommitted, and that is what gets reviewed.
  - Discard asks "Discard changes to <file>?", explaining that the removed lines include the agent's edits since the last commit and that it can't be undone, with Cancel and a destructive **Discard**.
- **08b-remote-changes-offline.** The scope card reads "All changes as of 4 min ago · cached". Hunk actions, Stage, Commit and editing are disabled. Comments still work and are kept as drafts. The bar reads "2 comments saved as drafts · Send Review to <agent> · Sends after <machine> reconnects".
- **08c-remote-loading.** "Loading N files…": the file list fills in as each file's diff arrives, and the diff pane shows skeleton hunks with progress.

## Architecture

### LeoKit (`Packages/LeoKit/Sources/LeoKit/Review/`)

- `LeoDiffScope`: `.allChanges`, `.uncommitted`, `.commit(sha)`. (`.lastTurn` is reserved and not implemented.)
- `LeoGitWorkspace` (overview) gains:
  - `baseRef()`: `origin/HEAD`'s target, else local `main`, else `master`. The base is per agent, cached for the session, and changeable from the scope menu's "Compare with…" item, which lists local branches.
  - `changes(in: LeoDiffScope) async throws -> LeoChangeSet`. The commands per scope:
    - All changes: `git merge-base HEAD <base>`, then `git diff -M --no-ext-diff -U3 <mb> --`, plus `git diff --numstat -z`.
    - Uncommitted: `git status --porcelain=v2 -z`, plus `git diff -M HEAD --` for tracked files. Untracked files are read through `LeoFileAccess` and become all-added diffs.
    - Commit: `git show -M --format=… <sha> --`.
    - Hide Whitespace adds `-w`.
  - `versions(of path:) -> LeoFileVersions`: the merge-base, HEAD and index blobs (`git show <rev>:<path>`, `git show :<path>`), each fetched when first needed.
  - Mutations, serialized: `stage(_ patch:)` = `git apply --cached --recount -` (patch on stdin); `unstage(_ patch:)` = the same with `-R`; `stageFile`/`unstageFile` = `git add -- p` / `git restore --staged -- p`; `commit(message:expectingIndex:)` = `git commit -F -`, refused when the index signature (HEAD oid plus `git diff --cached --raw`) no longer matches the one the form showed; `discard(path:oldPath:expecting:)` = `git restore --source=HEAD --staged --worktree -- p` (both paths for a rename), and for an untracked file, `LeoFileAccess.remove`, refused when the file's fingerprint (`LeoGitFingerprint`) no longer matches the one the sheet showed.
- `LeoUnifiedDiffParser` → `[LeoFileDiff]`: path, old path (rename), status, mode change, binary flag, submodule flag, and `[LeoHunk]` (ranges, header symbol text, lines with kind and old/new numbers).
- `LeoHunkClassifier`:
  - In All changes, each hunk's origin is classified from the file's three versions (merge-base B, HEAD H, working tree W): `committed` when H equals W over the hunk's new range, `uncommitted` when H equals B over the mapped range, and `mixed` otherwise. Mixed hunks show the Uncommitted chip and actions.
  - In Uncommitted, the stage state is classified from H, the index I, and W: `staged` (I = W over the range), `unstaged` (I = H), or `partly`.
  - The committed chip's SHA comes from `git blame --porcelain -L a,b HEAD -- p` over the hunk's new lines (the newest commit wins). It is fetched lazily when the hunk scrolls into view.
- `LeoHunkGuard`: the shared stale check run right before Revert, Stage and Unstage. It compares the shown hunk's lines with a fresh read, and the action is refused when they differ. `LeoHunkActions` holds the Revert, Stage and Unstage hunk logic (it absorbed the earlier `LeoDiffEditRule`, now deleted).
- `LeoTextDecoding` (`Text/`): decodes file bytes for diffing and editing, shared with `LeoFileVersions`.
- `LeoPatchBuilder`: builds a valid unified patch for a chosen set of hunks (index→worktree for Stage, HEAD→index for Unstage), and a reverse patch for Revert.
- `LeoReviewComment`: id, path, side (old/new), line, the anchored line's text and its ±2 context lines, body, state (`.draft` / `.pending`, with `pendingBody` holding the words being reworded while a reword box is open), and created-at.
- `LeoReviewAnchor.resolve(_:in:)`: re-finds a comment after the diff refreshes. It tries the exact line text within ±20 lines of the old position, then context matching. If both fail, the comment is marked **outdated**; it is kept, shown at the top of its file, and still sent.
- `LeoReviewMessage.format(comments:note:scope:agent:)` → `String`. Comments are grouped by file in path order, and each has its location and up to 6 quoted lines of code. A fixture test pins the format:

  ````
  Review of your changes (All changes vs main, 2 files, 3 comments):

  <overall note>

  ## macos/…/LeoEditorTabs.swift
  - L36 (new):
    ```swift
    closed.push(tab, index: index)
    ```
    Name this recentlyClosed? On its own `closed` reads like a Bool.
  ````

  When the text would exceed 32 KB, code quotes are dropped from the last comment backwards until it fits. The comments themselves are never dropped. If the comments alone exceed 32 KB, Send is disabled with "Review too long, send in parts", and the user deletes or shortens comments.

### App (`macos/Sources/Features/Leo/Changes/`, new)

- `LeoChangesModel` (`@MainActor`, one per row): scope, `LeoChangeSet`, per-file load state, the Viewed set, and the comment store. Refresh triggers:
  - opening the tab or navigator;
  - the agent's status leaving Working, from the attention feed;
  - any save through `LeoEditorDocumentStore` for this row;
  - ⌘R;
  - a `git status` poll every 3 s while Changes is visible and the agent is Working, refetching diffs only for files whose status entry changed.
  - A refresh keeps the scroll position and expanded state.
- **Viewed** is keyed by (agent, path, new-side blob SHA, or a content hash for the working tree). It clears when the file's content changes, and it persists for the session only.
- `LeoReviewDraftStore`: comments and the overall note per (host, agent), stored as JSON in Application Support. They survive quit and offline. Sending clears them, and so does the review bar's Discard after its confirmation.
- `LeoDiffViewController`: two engine text views (old, read-only; new, editable when its side is the working tree), aligned with `LeoTextProjection` spacers. Unchanged regions are `hidden` elements, and hunk headers and comment boxes are `gap` overlays (engine spec). Scrolling is synced. Inline view: one read-only text view over a synthesized document of context, removed and added lines, with old and new line numbers in a two-column gutter. Intra-line changes come from `LeoLineDiff`'s token diff.
- **Editing in the diff:** the new side is the row's `LeoEditorDocument` for that file (shared with any editor tab). Typing makes it dirty ("Edited by you · unsaved"), and ⌘S saves through the normal conflict-checked path. The diff recomputes from the buffer 150 ms after the last keystroke. It is editable only in All changes and Uncommitted; one-commit scope and the Inline view are read-only.
- **Revert** (All changes and Uncommitted only; in Uncommitted, Revert is disabled on staged and partly staged hunks with "Unstage first", because it changes only the working tree): `LeoPatchBuilder`'s reverse hunk is applied to the document's text in memory (base B→W for committed hunks; H→W for uncommitted hunks).
  - When the buffer was clean, the result is saved at once through `write(_:to:expecting:)`, and a "Reverted · Undo" notice appears. Undo restores the previous text with the same conflict-checked save; it is available until the file changes again.
  - When the buffer was dirty, the revert is an ordinary undoable edit in the buffer and nothing is saved.
  - If the hunk no longer matches the current text: "This hunk no longer applies. Open in Editor".
- **Send Review:** `LeoAgentMessageSender.send(target, text:)`.
  - `.sent`: the drafts clear, and a "Sent to <agent>" notice appears.
  - `.unreachable` / `.unauthorized`: the drafts stay and the review is marked "queued". It is sent automatically when the machine's registry status next becomes connected, and the user can Cancel the queue.
  - `.agentMissing`: the drafts stay, and the bar shows "<agent> isn't available".

### App git seam

`LeoChangesGitActions` (app, `Changes/`): the protocol through which `LeoChangesGitController` calls the stage, unstage, commit and discard mutations above; `LeoGitChangesSource` conforms.

### Existing types changed

`LeoRowPanes` (owns `LeoChangesModel`), `LeoEditorTabs` (pinned Changes tab), `LeoWorkspaceBrowserViewController` (navigator mode switcher: Files · Changes · Search · Outline), `LeoWorkspaceBrowserModel` (git status badges M/A/D/?/R and folder dots from the same status poll), toolbar (Changes +/− button, fed by `numstat`).

## Data flow

Agent writes a file → the status poll (or the agent going idle) → `LeoGitWorkspace.changes` → parse → classify → `LeoChangesModel` publishes → navigator rows and diff update. User comment → `LeoReviewDraftStore` → Send → `LeoReviewMessage.format` → `LeoAgentMessageSender`. Stage/Revert/Commit → `LeoGitWorkspace` mutation → immediate refresh.

## Error and edge cases

| Case | Behavior |
|---|---|
| Remote disconnect | 08b: cached change set, actions disabled with "<machine> is offline", comments allowed as drafts, Send queues. A refresh in flight fails quietly and keeps the cache. |
| Huge diff | A file whose diff is over 5,000 lines or 2 MB shows "Large diff · Load anyway". Over 1,000 changed files: the list shows the first 1,000, with "and N more · narrow with Search". |
| Binary file | A row with "Binary file changed (12 KB → 14 KB)" and Open; no hunks, no Viewed blob key (path + size instead). |
| Not a git repo / git < 2.23 | Overview rule: empty state instead of the navigator. |
| Detached HEAD | All changes still uses merge-base(HEAD, base). The scope card shows the short SHA in place of the branch. Commit is disabled with "Detached HEAD: check out a branch to commit". |
| No merge-base (unrelated history, shallow clone, base missing) | All changes falls back to the Uncommitted diff, labelled "No common ancestor with <base>, showing uncommitted changes". The scope menu offers "Compare with…". |
| Unborn HEAD (no commits) | Diffs are against the empty tree; every file is added; the first commit works. |
| File deleted under you | Its row shows D. An open comment box on it stays, and the comment is sent with its quoted code. |
| `index.lock` held (agent running git) | Mutations retry once after 500 ms, then show "Git is busy (index.lock). Try again". Read-only polls never take the lock (`GIT_OPTIONAL_LOCKS=0`). |
| Commit hook fails | A sheet shows the hook output (last 200 lines). The message stays in the form. |
| Agent is Working during commit | An inline note: "<agent> is still working; its next edits won't be in this commit". Not blocked. |
| Rename | R badge, header "old → new", hunks diffed across the rename. |
| Submodule / mode-only change | A row with a one-line description; no hunks. |

## Testing

- **TDD (LeoKit):**
  - parser fixtures: rename, binary, mode, submodule, no-newline-at-EOF, CRLF, a `\` line, an empty hunk header symbol, unicode paths with `core.quotepath=off`;
  - `LeoHunkClassifier` truth tables (committed, uncommitted, mixed; staged, unstaged, partly);
  - `LeoPatchBuilder` round-trip: building a patch and applying it with real `git apply --check` in a temp repo;
  - `LeoReviewAnchor` (moved line, deleted line → outdated);
  - `LeoReviewMessage` fixture and 32 KB truncation;
  - scope fallbacks (no merge-base, unborn HEAD, detached).
- **Integration (temp repo, real git):** stage and unstage one of three hunks and check `git diff --cached`; commit; discard tracked and untracked; revert a committed hunk into a clean file and into a dirty buffer.
- **GUI captures:** 05a, 05b (both menus), 07 (light, with the discard sheet), 08b, 08c, on Dionysus with a scratch agent repo. Plus one Send Review delivered to the isolated daemon's stub agent, checking the received text.

## Acceptance criteria

1. All changes shows exactly the files and hunks of `git diff <merge-base>` for tracked files, with origin chips matching `git blame`.
2. Staging one hunk of three makes `git diff --cached` contain only that hunk; the row shows "1 of 3 hunks staged".
3. Commit creates a commit with the form's message on the current branch; the scope refreshes to show only what is left.
4. File Discard always shows the confirmation first, and it is the only file-changing action without an Undo. The review bar's Discard asks "Discard N comments?" before clearing drafts.
5. A comment survives an agent edit that moves its line by up to 20 lines, and appears as outdated if its line is deleted.
6. Send Review delivers one message in the documented format; with the machine offline, it is sent after reconnect without further input.
7. Editing the new side of a diff and pressing ⌘S saves through the conflict check; the same file open in an editor tab shows the same text.

## Open questions

1. ~~Comments in the Uncommitted scope~~ — **decided (Evan, 2026-12-05): Comment and Viewed are available in every scope**, Uncommitted included.

## Decisions made during build

- Revert is disabled in the Inline view (Inline is read-only).
- A review with only an overall note can't be sent: the review bar appears once there is a comment or draft.
- Send delivers a comment's saved words while a reword box is open.
- An unknown stage state in Uncommitted disables Revert with "Can't tell whether this hunk is staged".
- Revert is disabled on deleted files.
- Discard refuses, rather than re-prompting, when the file changed while the sheet was open.
- Esc or Cancel on a comment box with text asks "Discard this comment?".
- Leaving a file whose diff has unsaved edits keeps them in a background editor tab (opened on the first edit).
- Discard needs a saved buffer ("Save or undo your edits first").
- Comments need a saved buffer ("Save to comment"), like Stage.
