# Diff pane file switcher: implementation plan (Mac)

Spec: `docs/specs/2026-12-11-diff-file-switcher.md`; the spec wins any conflict. Mac only: iOS has no diff view, so there is no backlog item for it.

## Findings
- **Selection has one owner already.** `LeoChangesModel.selectedPath` (`macos/Sources/Features/Leo/Changes/LeoChangesModel.swift:58`, `@Published`).
  - The navigator writes it in `selectRow` (`UI/LeoChangesNavigatorViewController.swift:143-148`) and mirrors it in `syncList` (~343-357).
  - The diff host subscribes to it (`UI/LeoChangesDiffHostViewController.swift:44-46`) and selects `files.first` when it is nil (~135).
  - No extraction needed: the picker, prev/next and the menu all write `selectedPath`.
- **Navigator order** is `model.visibleFiles`, in git order, capped by `LeoChangesFileLimit.maxFiles` (1,000) unless `showsAllFiles` is set (`LeoChangesModel.swift:156-162`).
- **The model outlives the column.** It is made once per pane (`LeoRowPanes.swift:511`); closing the column only calls `changes?.setVisible(false)` (`:266-269`).
- **State locations:**
  - Viewed state: `model.isViewed(path)`.
  - View mode: per `LeoDiffViewController` (`:35-37`; `setViewMode` at `:921-933`).
  - `scrollAnchor` (`LeoChangesModel.swift:59`) is unused.
- **Patterns to reuse:**
  - Popover: `Editor/UI/LeoSymbolOutlineViewController.swift`, opened from `LeoEditorPaneViewController+Status.swift:118-130`.
  - Search field: `AgentBrowser/UI/LeoBrowserFindBar.swift`.
  - Rows: `LeoChangesRowCell` can be reused as is.
- **Tests:**
  - Swift Testing (`@MainActor struct`, `#expect`) under `macos/Tests/Leo/Changes/{,UI/}`, target `GhosttyTests`.
  - Snapshots are env-gated PNG renderers, as in `macos/Tests/Leo/LeoBriefSnapshots.swift`.

## Key equivalents
| Command | Key |
|---|---|
| Previous File / Next File | ⌃⌥⌘[ / ⌃⌥⌘] |
| Previous Change / Next Change | ⇧⌥⌘[ / ⇧⌥⌘] |

Checked against `src/config/Config.zig` and `MainMenu.xib`:
- No ctrl+alt+super bindings in `Config.zig`. The only ⌃⌥⌘ menu items are Dock →/↓.
- The only super+shift+alt default is `w` (`Config.zig:7160`).

Rejected because already taken:
- ⌘[ ⌘] and ⌃⌘[ ⌃⌘]: goto_split
- ⌥⌘arrows: goto_split
- ⌃⌘arrows: resize_split
- ⌘↑↓ and ⇧⌘↑↓: jump_to_prompt
- ⇧⌘[ ⇧⌘]: tabs
- ⌥⌘[ ⌥⌘]: Fold/Unfold

Terminal focus: check `SurfaceView.performKeyEquivalent` (`SurfaceView_AppKit.swift:1358-1420`). If the surface swallows these keys, register them with `MenuShortcutManager.registerFixedShortcut`, as `LeoSearchMenuShortcut.swift:17` does. The items are disabled whenever no diff is showing.

## Steps (one commit each; each message says "Mac only: iOS has no diff view")
1. **LeoKit navigation logic, test-first.**
   - New file `Packages/LeoKit/Sources/LeoKit/Review/LeoChangedFileNavigation.swift`:
     - `init(paths:current:)`
     - `previous`, `next` (no wrap), `index`, `isEmpty`
     - `static filter(_ files: [LeoChangedFile], query:)`
   - Filter rule: split the query on whitespace; every token must be a case-insensitive substring of the path. Order is kept; an empty query returns all.
   - Tests in `Packages/LeoKit/Tests/LeoKitTests/Review/LeoChangedFileNavigationTests.swift`:
     - order and the ends
     - zero files and one file
     - current is nil or missing: next is the first file, previous is nil
     - filter is case-insensitive, needs every token, keeps order
     - 1,000 paths, checking correctness only
2. **Model API, test-first.**
   - `LeoChangesModel` gets `fileNavigation` (built from `visibleFiles` and `selectedPath`), plus `selectPreviousFile()`, `selectNextFile()` and `select(path:)`. Each one only sets `selectedPath`.
   - Tests in `LeoChangesModelTests`:
     - prev/next move `selectedPath` in order
     - nothing happens at the ends
     - the order respects the cap
3. **Header controls, test-first.** Change `UI/LeoDiffHeaders.swift` (`LeoDiffFileHeaderView`):
   - **Path label** becomes a borderless NSButton with a trailing small `chevron.down`, accessibility label "Changed Files", and an `onPickFile(NSView)` callback. Keep `titleText`.
   - **File buttons:** `previousFileButton` / `nextFileButton` (`arrow.up.doc` / `arrow.down.doc`, tooltips "Previous File" / "Next File"). They sit before the hunk chevrons, separated by a divider or 12 pt so they read as their own group.
   - **File list button:** `fileListButton` (`sidebar.left`, "Show File List", on/off state).
   - **Hunk buttons:** accessibility labels become "Previous Change" / "Next Change".
   - **State:** `setFileNavigation(LeoDiffFileNavigationState{hasPrevious, hasNext, hasFiles, isFileListShown, isAvailable})`.
     - When `isAvailable` is false (diff hosted outside Changes), the new controls are hidden.
     - With zero files, they are disabled.
   - Tests in `UI/LeoDiffFileHeaderNavigationTests.swift`:
     - enablement for first, middle, last, one file and zero files
     - file list button state
     - every symbol resolves
     - the path button fires `onPickFile`
4. **Wiring, test-first.**
   - **Diff side:** `LeoDiffViewController` forwards the header closures to hooks. `LeoChangesDiffHostViewController` sets them:
     - picker opens step 6
     - prev/next call the model
     - the file list button calls `rowPane.toggleChangesFileList()`
     - header state refreshes on `$selectedPath`, `$changeSet` and the browser open/mode state
   - **Pane side (`LeoRowPane`):** add `isChangesFileListShown` (browser open && mode == .changes) and `toggleChangesFileList()`. Toggle opens the browser through the same API as `browseLeoAgentFiles:` plus `setNavigatorMode(.changes)`, or closes the column when it is already shown.
   - **Navigator side:** `syncList` scrolls the selected row into view when the selection changes from outside.
   - **Switching files:** scroll to the top and keep the view mode, carrying `viewMode` over if a new controller is built per file.
   - Tests in `LeoChangesDiffHostTests`:
     - Inline survives a switch
     - scroll is at the top
     - header state follows the selection
   - Tests in `LeoRowPanesChangesTests`:
     - toggle on a closed column opens Changes mode with the current file selected
     - a second toggle closes it
     - a column open in Files mode switches to Changes and does not close
5. **Menu items, test-first validation.**
   - `MainMenu.xib`: after "Show Changes" (~504), add a separator, then Previous File, Next File, Previous Change, Next Change, with `target="-1"`.
   - Actions in `LeoToolActions.swift`, next to `toggleLeoChangesTab` (:81):
     - selectors `showPreviousLeoChangedFile:`, `showNextLeoChangedFile:`, `showPreviousLeoChange:`, `showNextLeoChange:`
     - they resolve through `leoSession?.panes.active`; hunk navigation needs a weak diff-host handle
   - Validation goes in `validateLeoToolMenuItem` (:105+), backed by pure statics in the style of `LeoMenuCommands.canSwitchEditorTabs`:
     - every item needs `content == .changes` and a loaded diff
     - file items need a neighbour
     - change items need a hunk
   - Tests:
     - `LeoChangesMenuCommandsTests` covers the validation statics.
     - A menu test checks that the four items exist with the right keys.
     - A collision test parses `MainMenu.xib` and asserts no other item has the same key and modifiers.
   - Record the `SurfaceView` finding.
6. **Picker popover.** New file `UI/LeoChangedFilePickerViewController.swift`:
   - `NSSearchField` above a view-based `NSTableView` that reuses `LeoChangesRowCell` (action closures nil, stage/discard hidden)
   - a transient `NSPopover` of about 480×420, anchored on the path button
   - reloads on each filter change
   - on open, selects the current file and scrolls it into view
   - the search delegate handles `moveUp:` / `moveDown:` (table selection), `insertNewline:` (`model.select(path:)`, then close) and `cancelOperation:` (close)
   - clicking a row picks it
   - when `fileLimit.hidden > 0`, a footer "and N more · Show All" sets `showsAllFiles`
   - Tests in `UI/LeoChangedFilePickerTests.swift`:
     - open selects the current file
     - typing filters
     - Down then Return selects
     - Esc leaves the selection alone
     - 1,000 rows, correctness only
7. **Snapshots.** `UI/LeoDiffHeaderSnapshots.swift`, gated on `LEO_DIFF_HEADER_SNAPSHOTS=<dir>`, rendered light and dark:
   - header at the middle file, at the first file, with one file, with zero files, and with the file list on
   - the picker with 878 rows filtered by "leo/changes"
   - Inspect every PNG.
8. **Gate.**
   - `swiftlint lint --strict` at the root and in `Packages/LeoKit`
   - full LeoKit `swift test` and the Changes suites, under `heavy` after checking load average
9. **Live screenshot.**
   - Debug app plus an isolated daemon (memory `isolated-leo-daemon-recipe`), on a scratch repo with about 900 changes and the browser column closed.
   - Open the picker, type a filter, and capture with Peekaboo `--capture-engine cg`.
   - Exercise ⌃⌥⌘] and ⇧⌥⌘] with the terminal focused, then with the diff focused.
   - Send keys only to scratch agents, and screenshot focus first.
   - Quit the debug pid and delete the scratch DerivedData.

## Verification commands
- LeoKit: `cd Packages/LeoKit && swift test --filter LeoChangedFileNavigationTests`
- Mac, run in the background (add `TEST_RUNNER_LEO_HOST_TESTS=1` for `.hostOnly` suites):
  `cd macos && heavy env DEVELOPER_DIR=/Applications/Xcode-26.3.0.app/Contents/Developer xcodebuild test -project Ghostty.xcodeproj -scheme Ghostty -destination 'platform=macOS,arch=arm64' -derivedDataPath <scratch>/dd -skipMacroValidation CODE_SIGNING_ALLOWED=NO -only-testing:GhosttyTests/<Suite> ...`
- Snapshots: the same command with `TEST_RUNNER_LEO_DIFF_HEADER_SNAPSHOTS=<abs dir>` and `-only-testing:GhosttyTests/LeoDiffHeaderSnapshots`
- Delete `<scratch>/dd` when done.

## Notes
- Synchronized folder groups should pick up new files with no pbxproj edits; confirm on the first build.
- Visual styling and popover layout are not test-first; the snapshots and the live screenshot cover them.
- Risk: if `arrow.up.doc` / `arrow.down.doc` don't exist, fall back to `doc.badge.arrow.up` or `chevron.up.2`.
