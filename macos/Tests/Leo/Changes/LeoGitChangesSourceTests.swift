import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Which of `git status`'s entries the probe reads the bytes of.
struct LeoGitChangesSourceTests {
    private func entry(
        _ path: String, kind: LeoGitStatusEntry.Kind = .ordinary, index: Character = ".", worktree: Character = "M",
        submodule: LeoGitSubmoduleState? = nil, lossy: Bool = false
    ) -> LeoGitStatusEntry {
        var entry = LeoGitStatusEntry(
            kind: kind, path: path, index: index, worktree: worktree, submodule: submodule, modes: nil, headOID: nil, indexOID: nil)
        entry.pathIsLossy = lossy
        return entry
    }

    @Test func aFileOnDiskThatDiffersFromTheIndexIsHashed() {
        let entries = [
            entry("modified.txt"), entry("untracked.txt", kind: .untracked, index: "?", worktree: "?"),
            entry("added-then-edited.txt", index: "A", worktree: "M"),
        ]
        #expect(LeoGitChangesSource.pathsToHash(entries, skipping: []) == ["modified.txt", "untracked.txt", "added-then-edited.txt"])
    }

    @Test func deletedStagedOnlyIgnoredAndSubmoduleEntriesAreNotHashed() {
        let submodule = LeoGitSubmoduleState(commitChanged: true, hasTrackedChanges: false, hasUntrackedChanges: false)
        let entries = [
            entry("gone.txt", worktree: "D"), entry("staged-only.txt", index: "M", worktree: "."),
            entry("ignored.txt", kind: .ignored, index: "!", worktree: "!"), entry("vendor/lib", submodule: submodule),
            entry("caf\u{FFFD}.txt", lossy: true),
        ]
        #expect(LeoGitChangesSource.pathsToHash(entries, skipping: []).isEmpty)
    }

    @Test func filesKnownToBeLargeAreLeftOut() {
        let entries = [entry("big.log"), entry("small.txt")]
        #expect(LeoGitChangesSource.pathsToHash(entries, skipping: ["big.log"]) == ["small.txt"])
    }
}
