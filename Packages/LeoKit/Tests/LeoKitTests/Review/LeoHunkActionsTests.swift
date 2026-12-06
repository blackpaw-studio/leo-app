import Foundation
import Testing

@testable import LeoKit

struct LeoHunkActionsTests {
    typealias Item = LeoHunkActionItem

    static func enabled(_ action: LeoHunkAction) -> Item { Item(action: action, disabledReason: nil) }
    static func disabled(_ action: LeoHunkAction, _ reason: String) -> Item { Item(action: action, disabledReason: reason) }

    struct Case: CustomTestStringConvertible, Sendable {
        let name: String
        let context: LeoHunkActionContext
        let expected: [LeoHunkActionItem]
        var testDescription: String { name }
    }

    static let lossy = LeoHunkActions.lossyPathReason
    static let whitespace = LeoHunkActions.hideWhitespaceReason
    static let save = LeoHunkActions.saveToStageReason
    static let unstageFirst = LeoHunkActions.unstageFirstReason
    static let checking = LeoHunkActions.checkingReason
    static let offline = "Dionysus is offline"
    static let gone = LeoHunkActions.noWorkingFileReason

    static func context(
        _ kind: LeoHunkActionContext.Kind, offline: String? = nil, lossy: Bool = false, dirty: Bool = false, hideWhitespace: Bool = false,
        workingFile: Bool = true
    ) -> LeoHunkActionContext {
        LeoHunkActionContext(
            kind: kind, offlineMachine: offline, isLossyPath: lossy, isBufferDirty: dirty, hidesWhitespace: hideWhitespace,
            hasWorkingFile: workingFile)
    }

    static let cases: [Case] = [
        // One commit: read-only, Comment only, whatever else holds.
        Case(name: "commit scope: Comment only", context: context(.commit), expected: [enabled(.comment)]),
        Case(name: "commit scope offline: Comment still works", context: context(.commit, offline: "Dionysus"), expected: [enabled(.comment)]),
        // All changes: origin decides Stage.
        Case(
            name: "all changes, committed: Revert and Comment", context: context(.allChanges(.committed)),
            expected: [enabled(.revert), enabled(.comment)]),
        Case(
            name: "all changes, uncommitted: Revert, Stage, Comment", context: context(.allChanges(.uncommitted)),
            expected: [enabled(.revert), enabled(.stage), enabled(.comment)]),
        Case(
            name: "all changes, mixed shows as uncommitted", context: context(.allChanges(.mixed)),
            expected: [enabled(.revert), enabled(.stage), enabled(.comment)]),
        Case(
            name: "all changes, origin not worked out yet", context: context(.allChanges(nil)),
            expected: [disabled(.revert, checking), disabled(.stage, checking), enabled(.comment)]),
        // Uncommitted: stage state decides Stage / Unstage, and Revert waits for an unstage.
        Case(
            name: "uncommitted, unstaged", context: context(.uncommitted(.unstaged)),
            expected: [enabled(.revert), enabled(.stage), enabled(.comment)]),
        Case(
            name: "uncommitted, staged: Unstage first", context: context(.uncommitted(.staged)),
            expected: [disabled(.revert, unstageFirst), enabled(.unstage), enabled(.comment)]),
        Case(
            name: "uncommitted, partly staged: both, Unstage first", context: context(.uncommitted(.partly)),
            expected: [disabled(.revert, unstageFirst), enabled(.stage), enabled(.unstage), enabled(.comment)]),
        Case(
            name: "uncommitted, not worked out yet", context: context(.uncommitted(nil)),
            expected: [disabled(.revert, checking), disabled(.stage, checking), enabled(.comment)]),
        // A dirty buffer: git would stage the disk, not what is shown. Revert is an undoable edit.
        Case(
            name: "dirty buffer: Save to stage", context: context(.uncommitted(.unstaged), dirty: true),
            expected: [enabled(.revert), disabled(.stage, save), enabled(.comment)]),
        Case(
            name: "dirty buffer: Save to unstage too", context: context(.uncommitted(.partly), dirty: true),
            expected: [disabled(.revert, unstageFirst), disabled(.stage, save), disabled(.unstage, save), enabled(.comment)]),
        Case(
            name: "dirty buffer in all changes", context: context(.allChanges(.uncommitted), dirty: true),
            expected: [enabled(.revert), disabled(.stage, save), enabled(.comment)]),
        // Hide Whitespace: the shown hunks aren't the bytes.
        Case(
            name: "hide whitespace makes it read-only", context: context(.uncommitted(.staged), hideWhitespace: true),
            expected: [disabled(.revert, whitespace), disabled(.unstage, whitespace), enabled(.comment)]),
        Case(
            name: "hide whitespace beats a dirty buffer", context: context(.allChanges(.uncommitted), dirty: true, hideWhitespace: true),
            expected: [disabled(.revert, whitespace), disabled(.stage, whitespace), enabled(.comment)]),
        // A lossy name: git can't be told which file.
        Case(
            name: "lossy path: only Comment", context: context(.uncommitted(.unstaged), lossy: true, hideWhitespace: true),
            expected: [disabled(.revert, lossy), disabled(.stage, lossy), enabled(.comment)]),
        // Offline beats everything; comments are kept as drafts.
        Case(
            name: "offline beats every other reason", context: context(.uncommitted(.partly), offline: "Dionysus", lossy: true, dirty: true),
            expected: [disabled(.revert, offline), disabled(.stage, offline), disabled(.unstage, offline), enabled(.comment)]),
        Case(
            name: "offline with the origin unknown", context: context(.allChanges(nil), offline: "Dionysus"),
            expected: [disabled(.revert, offline), disabled(.stage, offline), enabled(.comment)]),
        // A deleted file has no working text to revert into.
        Case(
            name: "deleted file: no Revert target", context: context(.uncommitted(.unstaged), workingFile: false),
            expected: [disabled(.revert, gone), enabled(.stage), enabled(.comment)]),
    ]

    @Test(arguments: cases) func truthTable(_ test: Case) {
        #expect(LeoHunkActions.actions(for: test.context) == test.expected)
    }

    @Test func offlineReasonNamesTheMachine() {
        #expect(LeoHunkActions.offlineReason("Dionysus") == "Dionysus is offline")
    }

    @Test func itemIsEnabledOnlyWithoutAReason() {
        #expect(Self.enabled(.stage).isEnabled)
        #expect(!Self.disabled(.stage, "x").isEnabled)
    }
}
