import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A submodule row can be staged and viewed, but there is no file to discard.
@MainActor
struct LeoRowSubmoduleTests {
    private func row(submodule: Bool) -> LeoChangesRowModel {
        let diff = LeoFileDiff(
            path: "vendor/lib", oldPath: nil, status: .modified, similarity: nil, oldMode: "160000", newMode: "160000", isBinary: false,
            isSubmodule: submodule, hunks: [], isValidUTF8: true, oldBlob: nil, newBlob: nil)
        return LeoChangesRowModel(
            file: LeoChangedFile(diff: diff, state: .loaded, additions: nil, deletions: nil), hasUncommittedEdits: true, commentCount: 0,
            isViewed: false)
    }

    @Test func aSubmoduleRowDoesNotOfferDiscard() {
        #expect(!row(submodule: true).canDiscard)
        #expect(row(submodule: false).canDiscard)
    }

    @Test func theSelectedSubmoduleRowShowsOpenButNotDiscard() {
        var model = row(submodule: true)
        model.stage = .unstaged
        let cell = LeoChangesRowCell(identifier: NSUserInterfaceItemIdentifier("row"))
        cell.show(model, isSelected: true, isBusy: false)
        #expect(!cell.offersDiscard)
        var regular = row(submodule: false)
        regular.stage = .unstaged
        cell.show(regular, isSelected: true, isBusy: false)
        #expect(cell.offersDiscard)
    }
}
