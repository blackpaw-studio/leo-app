#!/usr/bin/env bash
# Builds a scratch git repository for reviewing in Leo's Changes tab (05a/05b captures):
#
#   scripts/ide-fixtures/make-changes-repo.sh <dir> [--full]
#
# <dir> must not exist (or be empty). The repo has `main` and a branch `feat/reopen-tab` with four
# commits, plus uncommitted edits. Default set (the 05a mockup): six files, three of them with
# uncommitted edits. `--full` adds the edge cases: an untracked file, a committed rename, a binary
# that changed size, an unstaged deletion, a staged edit, a partly staged file, and a 6,000-line
# file (over the "Large diff" threshold).
#
# The content is fixed. Commit times are relative to now, so the Commit menu reads "26 min ago"
# like the mockup; set LEO_FIXTURE_EPOCH=<unix seconds> to pin them and get identical commit ids.
set -euo pipefail

dir="${1:?usage: make-changes-repo.sh <dir> [--full]}"
full=0
[[ "${2:-}" == "--full" ]] && full=1
if [[ -e "$dir" && -n "$(ls -A "$dir" 2>/dev/null)" ]]; then
  echo "refusing to use $dir: it is not empty" >&2
  exit 1
fi
mkdir -p "$dir"
cd "$dir"

# Nothing from the machine's git config reaches the fixture.
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME="leo-app" GIT_AUTHOR_EMAIL="leo-app@example.invalid"
export GIT_COMMITTER_NAME="leo-app" GIT_COMMITTER_EMAIL="leo-app@example.invalid"
git init -q -b main
git config commit.gpgsign false
git config core.autocrlf false

epoch="${LEO_FIXTURE_EPOCH:-$(date +%s)}"
commit() { # <message> <minutes ago>
  local when=$((epoch - $2 * 60))
  git add -A
  GIT_AUTHOR_DATE="$when +0000" GIT_COMMITTER_DATE="$when +0000" git commit -q -m "$1"
}

tabs=macos/Sources/Features/Leo/Editor/LeoEditorTabs.swift
stack=macos/Sources/Features/Leo/Editor/LeoClosedTabStack.swift
legacy=macos/Sources/Features/Leo/Editor/LeoEditorLegacyTabCache.swift
strip=macos/Sources/Features/Leo/Editor/UI/LeoEditorTabsViewController.swift
tests=macos/Tests/LeoTests/LeoEditorTabsTests.swift
menu=macos/Sources/Features/Leo/LeoMenuCommands.swift
mkdir -p "$(dirname "$tabs")" "$(dirname "$strip")" "$(dirname "$tests")"

# ---- main -----------------------------------------------------------------------------------
cat > "$tabs" <<'SWIFT'
import Combine
import Foundation

/// One row's open files, in tab order.
@MainActor final class LeoEditorTabs: ObservableObject {
    @Published private(set) var tabs: [LeoEditorTab] = []
    private var cache = LeoEditorLegacyTabCache()
    private let documents: LeoEditorDocumentStore
    @Published private(set) var selectedID: LeoEditorTab.ID?

    init(documents: LeoEditorDocumentStore) {
        self.documents = documents
    }

    var selected: LeoEditorTab? {
        tabs.first { $0.id == selectedID }
    }

    func open(_ file: LeoFileID) {
        if let existing = tabs.first(where: { $0.file == file }) {
            selectedID = existing.id
            return
        }
        let tab = LeoEditorTab(file: file)
        tabs.append(tab)
        selectedID = tab.id
    }

    /// Closes a tab.
    func close(_ id: LeoEditorTab.ID) {
        guard let index = tabs.firstIndex(where: { $0.id == id }) else { return }
        tabs.remove(at: index)
        cache.forget(id)
        if selectedID == id {
            selectedID = tabs[safe: min(index, tabs.count - 1)]?.id
        }
    }

    func select(_ id: LeoEditorTab.ID) {
        guard tabs.contains(where: { $0.id == id }) else { return }
        selectedID = id
    }

    func move(from source: Int, to destination: Int) {
        guard tabs.indices.contains(source) else { return }
        let tab = tabs.remove(at: source)
        tabs.insert(tab, at: min(destination, tabs.count))
    }

    func closeAll() {
        tabs.removeAll()
        selectedID = nil
    }
}
SWIFT
cat > "$legacy" <<'SWIFT'
import Foundation

/// Remembers closed tabs by id so they can be restored.
struct LeoEditorLegacyTabCache {
    private var entries: [LeoEditorTab.ID: LeoEditorTab] = [:]

    mutating func remember(_ tab: LeoEditorTab) {
        entries[tab.id] = tab
    }

    mutating func forget(_ id: LeoEditorTab.ID) {
        entries[id] = nil
    }

    func recall(_ id: LeoEditorTab.ID) -> LeoEditorTab? {
        entries[id]
    }

    var count: Int { entries.count }
    var isEmpty: Bool { entries.isEmpty }
    func contains(_ id: LeoEditorTab.ID) -> Bool { entries[id] != nil }
}
SWIFT
cat > "$strip" <<'SWIFT'
import AppKit

/// The strip above an editor pane.
final class LeoEditorTabsViewController: NSViewController {
    let tabs: LeoEditorTabs
    private let bar = LeoEditorTabBar()

    init(tabs: LeoEditorTabs) {
        self.tabs = tabs
        super.init(nibName: nil, bundle: nil)
    }

    required init?(coder: NSCoder) { nil }

    override func loadView() {
        view = bar
    }

    func refresh() {
        bar.update(tabs.tabs.map { LeoEditorTabBar.Item(title: $0.title) })
    }
}
SWIFT
cat > "$tests" <<'SWIFT'
import XCTest

@testable import Ghostty

final class LeoEditorTabsTests: XCTestCase {
    func testClosingSelectsNeighbor() {
        let sut = makeTabs(["a", "b", "c"])
        sut.close(sut.tabs[1].id)
        XCTAssertEqual(sut.selected?.file.name, "c")
    }

    func testOpeningTwiceSelectsTheExistingTab() {
        let sut = makeTabs(["a", "b"])
        sut.open(LeoFileID(path: "a"))
        XCTAssertEqual(sut.tabs.count, 2)
    }

    func testCloseAllEmptiesTheStrip() {
        let sut = makeTabs(["a", "b"])
        sut.closeAll()
        XCTAssertTrue(sut.tabs.isEmpty)
    }

    func testMoveKeepsSelection() {
        let sut = makeTabs(["a", "b", "c"])
        sut.move(from: 0, to: 2)
        XCTAssertEqual(sut.selected?.file.name, "c")
    }

    private func makeTabs(_ files: [String]) -> LeoEditorTabs {
        let sut = LeoEditorTabs(documents: .stub)
        files.forEach { sut.open(LeoFileID(path: $0)) }
        return sut
    }
}
SWIFT
cat > "$menu" <<'SWIFT'
import AppKit

enum LeoMenuCommands {
    static let closeTab = "Close Tab"
    static let nextTab = "Show Next Tab"
    static let previousTab = "Show Previous Tab"
    static let reopen = "Reopen Closed Tab"
}
SWIFT
if (( full )); then
  mkdir -p macos/Resources macos/Sources/Features/Leo/Editor macos/Tests/Fixtures
  helpers=macos/Sources/Features/Leo/Editor/LeoEditorHelpers.swift
  cat > "$helpers" <<'SWIFT'
import Foundation

enum LeoEditorHelpers {
    static func displayName(_ path: String) -> String {
        (path as NSString).lastPathComponent
    }
}
SWIFT
  { printf '\x89PNG\r\n\x1a\n\0\0\0\rIHDR'; head -c 12000 /dev/zero | tr '\0' 'a'; } > macos/Resources/icon.png
  printf 'staged one\nstaged two\nstaged three\n' > macos/Sources/Features/Leo/LeoStagedExample.swift
  printf 'doomed\n' > macos/Sources/Features/Leo/LeoDoomed.swift
  for part in one two three; do
    for n in $(seq 1 12); do echo "$part line $n"; done
  done > macos/Sources/Features/Leo/LeoPartlyStaged.swift
fi
commit "Initial import" 600

# ---- feat/reopen-tab: four commits ahead of main -------------------------------------------
git switch -q -c feat/reopen-tab
(( full )) && { git mv macos/Sources/Features/Leo/Editor/LeoEditorHelpers.swift macos/Sources/Features/Leo/Editor/LeoEditorTabHelpers.swift; sed -i.bak 's/enum LeoEditorHelpers/enum LeoEditorTabHelpers/' macos/Sources/Features/Leo/Editor/LeoEditorTabHelpers.swift; rm -f macos/Sources/Features/Leo/Editor/LeoEditorTabHelpers.swift.bak; }
sed -i.bak 's|^/// One row.s open files, in tab order.|/// One row'"'"'s open files, in tab order, plus the tabs closed since the\n/// row was shown, so Reopen Closed Tab (⇧⌘T) can bring them back.|; s|    private var cache = LeoEditorLegacyTabCache()|    private var closed = LeoClosedTabStack(limit: 20)|; s|        cache.forget(id)|        closed.forget(id)|' "$tabs"
rm -f "$tabs.bak"
cat > "$stack" <<'SWIFT'
import Foundation

/// The most recently closed tabs, newest last, capped at `limit`.
struct LeoClosedTabStack {
    private(set) var entries: [(tab: LeoEditorTab, index: Int)] = []
    let limit: Int

    init(limit: Int) {
        self.limit = limit
    }

    mutating func push(_ tab: LeoEditorTab, index: Int) {
        entries.append((tab, index))
        if entries.count > limit { entries.removeFirst(entries.count - limit) }
    }

    mutating func pop() -> (tab: LeoEditorTab, index: Int)? {
        entries.popLast()
    }

    mutating func forget(_ id: LeoEditorTab.ID) {
        entries.removeAll { $0.tab.id == id }
    }
}
SWIFT
commit "Add LeoClosedTabStack with a 20-entry cap" 41
git rm -q "$legacy"
(( full )) && { { printf '\x89PNG\r\n\x1a\n\0\0\0\rIHDR'; head -c 14000 /dev/zero | tr '\0' 'b'; } > macos/Resources/icon.png; seq 1 6000 | sed 's/^/big file line /' > macos/Tests/Fixtures/big.txt; }
commit "Replace legacy tab cache with LeoClosedTabStack" 26
sed -i.bak 's|    static let reopen = "Reopen Closed Tab"|    static let reopen = "Reopen Closed Tab"\n    static let reopenShortcut = "⇧⌘T"|' "$menu"
rm -f "$menu.bak"
commit "Add File > Reopen Closed Tab (shift-cmd-T)" 14

# ---- uncommitted work ----------------------------------------------------------------------
python3 - "$tabs" "$strip" "$tests" <<'PY'
import sys
tabs, strip, tests = sys.argv[1:4]
text = open(tabs).read()
text = text.replace("    /// Closes a tab.\n", "    /// Closes a tab and remembers it for Reopen Closed Tab.\n")
text = text.replace("        tabs.remove(at: index)\n        closed.forget(id)\n", "        let tab = tabs.remove(at: index)\n        closed.push(tab, index: index)\n")
text = text.replace("selectedID = tabs[safe: min(index, tabs.count - 1)]?.id", "selectedID = tabs[safe: max(0, min(index, tabs.count - 1))]?.id")
text = text.replace("    func select(_ id", """    /// Reopens the most recently closed tab at its old index.
    func reopenClosedTab() -> Bool {
        guard let (tab, index) = closed.pop() else { return false }
        tabs.insert(tab, at: min(index, tabs.count))
        selectedID = tab.id
        return true
    }

    func select(_ id""")
open(tabs, "w").write(text)

text = open(strip).read()
text = text.replace("        bar.update(tabs.tabs.map { LeoEditorTabBar.Item(title: $0.title) })", "        bar.update(tabs.tabs.map { LeoEditorTabBar.Item(title: $0.title, isSelected: $0.id == tabs.selectedID) })")
open(strip, "w").write(text)

text = open(tests).read()
text = text.replace("    private func makeTabs", """    func testReopenBringsBackTheLastClosedTab() {
        let sut = makeTabs(["a", "b", "c"])
        sut.close(sut.tabs[1].id)
        XCTAssertTrue(sut.reopenClosedTab())
        XCTAssertEqual(sut.tabs.map(\\.file.name), ["a", "b", "c"])
    }

    func testReopenWithNothingClosedReturnsFalse() {
        XCTAssertFalse(makeTabs(["a"]).reopenClosedTab())
    }

    func testStackKeepsOnlyTheLastTwenty() {
        let sut = makeTabs((0..<25).map { "f\\($0)" })
        sut.tabs.forEach { sut.close($0.id) }
        XCTAssertEqual(sut.closedCount, 20)
    }

    private func makeTabs""")
open(tests, "w").write(text)
PY

if (( full )); then
  mkdir -p docs
  printf 'Scratch notes the agent has not added yet.\n' > docs/notes.md
  printf 'staged one\nstaged two EDITED\nstaged three\nstaged four\n' > macos/Sources/Features/Leo/LeoStagedExample.swift
  git add macos/Sources/Features/Leo/LeoStagedExample.swift
  rm macos/Sources/Features/Leo/LeoDoomed.swift
  python3 - <<'PY'
path = "macos/Sources/Features/Leo/LeoPartlyStaged.swift"
lines = open(path).read().split("\n")
lines[1] = "one line 2 EDITED"
lines[14] = "two line 3 EDITED"
lines[30] = "three line 7 EDITED"
open(path, "w").write("\n".join(lines))
PY
  printf 'y\nn\nn\n' | git add -p macos/Sources/Features/Leo/LeoPartlyStaged.swift > /dev/null
fi
echo "Created $dir on $(git rev-parse --abbrev-ref HEAD) ($(git status --porcelain | wc -l | tr -d ' ') uncommitted paths)"
