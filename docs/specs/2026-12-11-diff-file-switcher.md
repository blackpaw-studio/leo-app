# Diff pane file switcher (Mac)

## Problem
The Changes diff pane cannot change which file it shows. The only file list is
the Files navigator's Changes mode, which sits in a separate column that can be
closed while the Changes tab is open (often is). The header's ˄ ˅ chevrons step
hunks, and the path label is inert. Result: you are stuck on one file.

## Platform
Mac only. The IDE / Changes pane exists only in the Mac app; iOS has no diff view.

## What we add (all three, in the diff header)
1. **Clickable path → file picker.** Clicking the path label (add a small
   chevron affordance) opens a popover listing every changed file in navigator
   order: icon, name, folder, +/- counts, Viewed state. A search field at the top
   filters by path (case-insensitive substring/fuzzy). Arrow keys + Return pick;
   Esc closes. The current file is highlighted and scrolled into view. It must stay
   fast at ~1,000 files (the screenshot case is 878).
2. **Previous / next file.** Two buttons beside the hunk chevrons (visually
   distinct from them, e.g. file-arrow symbols with tooltips "Previous File" /
   "Next File"). Order = the navigator's order. Disabled at the ends (no wrap).
   Menu items with key equivalents so they work by keyboard; the hunk commands get
   key equivalents too. Keys must not collide with Ghostty defaults or existing
   menu items (note ⌘[ ⌘] and ⌥⌘arrows are goto_split); the plan picks and
   verifies them.
3. **Show file list.** A header button (sidebar symbol, tooltip "Show File
   List") that opens the browser column in Changes mode with the current file
   selected. If the column is already open in Changes mode, the button reads as
   on and toggles it closed.

## Invariants
- One source of truth for the selected changed file: picking via picker,
  prev/next, or the navigator all update the same selection, and the navigator
  (if open) reflects it.
- Switching files resets scroll to the top of the new diff (or first hunk) and
  keeps the Side by Side / Inline choice.
- Works with zero changed files (controls disabled) and one file (prev/next disabled).

## Out of scope
Tree view in the picker, multi-file scroll view, iOS.

## Verification
Unit tests for ordering/prev-next/filter logic; snapshot of the header; live
screenshot of the debug app with picker open and the column closed.
