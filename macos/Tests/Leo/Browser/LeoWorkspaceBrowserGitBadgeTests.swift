import AppKit
import Testing

@testable import Ghostty
@testable import LeoKit

/// Git status in the Files navigator: a letter on each changed file and a dot on every folder that
/// holds one.
@MainActor
struct LeoWorkspaceBrowserGitBadgeTests {
    private func entry(_ status: Character, _ worktree: Character = ".", kind: LeoGitStatusEntry.Kind = .ordinary) -> LeoGitStatusEntry {
        LeoGitStatusEntry(
            kind: kind, path: "p", index: status, worktree: worktree, submodule: nil, modes: nil, headOID: nil, indexOID: nil)
    }

    @Test func statusEntriesMapToBadgeLetters() {
        #expect(LeoGitBadge(entry: entry(".", "M"))?.letter == "M")
        #expect(LeoGitBadge(entry: entry("M", "."))?.letter == "M")
        #expect(LeoGitBadge(entry: entry("A", "."))?.letter == "A")
        #expect(LeoGitBadge(entry: entry("A", "M"))?.letter == "A")
        #expect(LeoGitBadge(entry: entry(".", "D"))?.letter == "D")
        #expect(LeoGitBadge(entry: entry("D", "."))?.letter == "D")
        #expect(LeoGitBadge(entry: entry("R", ".", kind: .renamed(from: "q", score: 90, isCopy: false)))?.letter == "R")
        #expect(LeoGitBadge(entry: entry("?", "?", kind: .untracked))?.letter == "?")
        #expect(LeoGitBadge(entry: entry("!", "!", kind: .ignored)) == nil)
    }

    @Test func badgesAndFolderDots() {
        let model = LeoWorkspaceBrowserModel(makeAccess: { _ in LeoFileAccessor.local() }, openFile: { _ in .opened })

        model.setGitBadges([
            "/repo/src/deep/a.swift": .modified, "/repo/src/b.swift": .added, "/repo/notes.txt": .untracked,
        ])

        #expect(model.badge(forFile: "/repo/src/deep/a.swift") == .modified)
        #expect(model.badge(forFile: "/repo/src/other.swift") == nil)
        // A folder gets a dot when anything beneath it changed, at any depth.
        #expect(model.hasChanges(inFolder: "/repo/src"))
        #expect(model.hasChanges(inFolder: "/repo/src/deep"))
        #expect(!model.hasChanges(inFolder: "/repo/docs"))
        // A name that only shares a prefix is not inside the folder.
        #expect(!model.hasChanges(inFolder: "/repo/sr"))
    }

    @Test func clearingTheStatusClearsEveryBadge() {
        let model = LeoWorkspaceBrowserModel(makeAccess: { _ in LeoFileAccessor.local() }, openFile: { _ in .opened })
        model.setGitBadges(["/repo/a.swift": .modified])

        model.setGitBadges([:])

        #expect(model.badge(forFile: "/repo/a.swift") == nil)
        #expect(!model.hasChanges(inFolder: "/repo"))
    }

    @Test func theRowShowsItsBadgeAndTheFolderItsDot() {
        let cell = LeoWorkspaceCellView(identifier: NSUserInterfaceItemIdentifier("x"))
        let file = LeoWorkspaceOutlineItem(.entry(LeoWorkspaceEntry(name: "a.swift", path: "/repo/a.swift", isFolder: false)))
        let folder = LeoWorkspaceOutlineItem(.entry(LeoWorkspaceEntry(name: "src", path: "/repo/src", isFolder: true)))

        cell.show(file, isUploading: false, badge: .modified, hasChangesBelow: false)
        #expect(cell.badgeLetter == "M")
        #expect(!cell.showsFolderDot)

        cell.show(folder, isUploading: false, badge: nil, hasChangesBelow: true)
        #expect(cell.badgeLetter == nil)
        #expect(cell.showsFolderDot)
    }

    @Test(arguments: [
        (LeoGitBadge.modified, "modified"), (.added, "added"), (.deleted, "deleted"), (.renamed, "renamed"), (.untracked, "untracked"),
    ])
    func voiceOverReadsTheStatusInWords(badge: LeoGitBadge, word: String) {
        let cell = LeoWorkspaceCellView(identifier: NSUserInterfaceItemIdentifier("x"))
        let file = LeoWorkspaceOutlineItem(.entry(LeoWorkspaceEntry(name: "a.swift", path: "/repo/a.swift", isFolder: false)))

        cell.show(file, isUploading: false, badge: badge, hasChangesBelow: false)

        #expect(cell.accessibilityLabel() == "a.swift, \(word)")
    }

    @Test func aFolderWithChangesBelowIsReadAsSuch() {
        let cell = LeoWorkspaceCellView(identifier: NSUserInterfaceItemIdentifier("x"))
        let folder = LeoWorkspaceOutlineItem(.entry(LeoWorkspaceEntry(name: "src", path: "/repo/src", isFolder: true)))

        cell.show(folder, isUploading: false, badge: nil, hasChangesBelow: true)

        #expect(cell.accessibilityLabel() == "src, has changes")
    }
}
