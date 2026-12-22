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
    static let saveComment = LeoHunkActions.saveToCommentReason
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
            expected: [enabled(.revert), disabled(.stage, save), disabled(.comment, saveComment)]),
        Case(
            name: "dirty buffer: Save to unstage too", context: context(.uncommitted(.partly), dirty: true),
            expected: [disabled(.revert, unstageFirst), disabled(.stage, save), disabled(.unstage, save), disabled(.comment, saveComment)]),
        Case(
            name: "dirty buffer in all changes", context: context(.allChanges(.uncommitted), dirty: true),
            expected: [enabled(.revert), disabled(.stage, save), disabled(.comment, saveComment)]),
        // Hide Whitespace: the shown hunks aren't the bytes.
        Case(
            name: "hide whitespace makes it read-only", context: context(.uncommitted(.staged), hideWhitespace: true),
            expected: [disabled(.revert, whitespace), disabled(.unstage, whitespace), enabled(.comment)]),
        Case(
            name: "hide whitespace beats a dirty buffer", context: context(.allChanges(.uncommitted), dirty: true, hideWhitespace: true),
            expected: [disabled(.revert, whitespace), disabled(.stage, whitespace), disabled(.comment, saveComment)]),
        // A lossy name: git can't be told which file.
        Case(
            name: "lossy path: only Comment", context: context(.uncommitted(.unstaged), lossy: true, hideWhitespace: true),
            expected: [disabled(.revert, lossy), disabled(.stage, lossy), enabled(.comment)]),
        // Offline beats everything; comments are kept as drafts.
        Case(
            name: "offline beats every other reason", context: context(.uncommitted(.partly), offline: "Dionysus", lossy: true, dirty: true),
            expected: [disabled(.revert, offline), disabled(.stage, offline), disabled(.unstage, offline), disabled(.comment, saveComment)]),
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

/// Moved from the diff-edit rule: when the diff's new side can be edited and when Revert shows,
/// one test per case.
struct LeoHunkActionsRevertRuleTests {
    static func context(
        _ kind: LeoHunkActionContext.Kind, lossy: Bool = false, hideWhitespace: Bool = false, inline: Bool = false,
        unavailable: Bool = false
    ) -> LeoHunkActionContext {
        LeoHunkActionContext(
            kind: kind, offlineMachine: nil, isLossyPath: lossy, isBufferDirty: false, hidesWhitespace: hideWhitespace,
            hasWorkingFile: true, isInline: inline, isStageStateUnavailable: unavailable)
    }

    static func revert(_ context: LeoHunkActionContext) -> LeoHunkActionItem? {
        LeoHunkActions.actions(for: context).first { $0.action == .revert }
    }

    static func readOnly(
        _ scope: LeoDiffScope = .allChanges, inline: Bool = false, hideWhitespace: Bool = false, lossy: Bool = false
    ) -> String? {
        LeoHunkActions.editReadOnlyReason(scope: scope, isInline: inline, hidesWhitespace: hideWhitespace, isLossyPath: lossy)
    }

    @Test func editableInAllChanges() { #expect(Self.readOnly(.allChanges) == nil) }
    @Test func editableInUncommitted() { #expect(Self.readOnly(.uncommitted) == nil) }
    @Test func readOnlyInCommitScope() { #expect(Self.readOnly(.commit("abc1234")) == LeoHunkActions.commitReason) }
    @Test func readOnlyInTurnScope() {
        let turn = LeoDiffScope.turn(LeoTurnRange(seq: 2, baseline: "a", end: "b"))
        #expect(Self.readOnly(turn) == "A turn's version can't be edited")
        #expect(Self.readOnly(turn, lossy: true) == LeoHunkActions.lossyPathReason)
    }

    @Test func aTurnHunkOffersRevertAndCommentOnly() {
        #expect(LeoHunkActions.actions(for: Self.context(.turn)).map(\.action) == [.revert, .comment])
        #expect(Self.revert(Self.context(.turn))?.isEnabled == true)
        #expect(Self.revert(Self.context(.turn, inline: true))?.disabledReason == LeoHunkActions.inlineReason)
        #expect(Self.revert(Self.context(.turn, hideWhitespace: true))?.disabledReason == LeoHunkActions.hideWhitespaceReason)
        #expect(Self.revert(Self.context(.turn, lossy: true))?.disabledReason == LeoHunkActions.lossyPathReason)
    }

    @Test func readOnlyInTheInlineView() { #expect(Self.readOnly(inline: true) == LeoHunkActions.inlineReason) }
    @Test func readOnlyWithHideWhitespace() { #expect(Self.readOnly(hideWhitespace: true) == "Turn off Hide Whitespace to edit") }
    @Test func readOnlyOnALossyPath() { #expect(Self.readOnly(lossy: true) == "This file name can't be used with git from Leo") }
    @Test func aLossyPathWinsOverEveryOtherReason() {
        #expect(Self.readOnly(.commit("abc1234"), inline: true, hideWhitespace: true, lossy: true) == LeoHunkActions.lossyPathReason)
    }

    @Test func revertIsEnabledOnAnUnstagedUncommittedHunk() {
        #expect(Self.revert(Self.context(.uncommitted(.unstaged)))?.isEnabled == true)
    }
    @Test func revertWaitsWhileTheStageStateIsBeingWorkedOut() {
        #expect(Self.revert(Self.context(.uncommitted(nil)))?.disabledReason == LeoHunkActions.checkingReason)
    }
    @Test func revertFailsClosedWhenTheStageStateCannotBeTold() {
        // The index couldn't be read: not "still working it out" but "can't tell".
        let context = Self.context(.uncommitted(nil), unavailable: true)
        #expect(Self.revert(context)?.disabledReason == "Can't tell whether this hunk is staged")
    }
    @Test func revertIsDisabledOnAStagedHunk() {
        #expect(Self.revert(Self.context(.uncommitted(.staged)))?.disabledReason == "Unstage first")
    }
    @Test func revertIsDisabledOnAPartlyStagedHunk() {
        #expect(Self.revert(Self.context(.uncommitted(.partly)))?.disabledReason == "Unstage first")
    }
    @Test func revertIsEnabledInAllChangesWithoutAStageState() {
        #expect(Self.revert(Self.context(.allChanges(.uncommitted)))?.isEnabled == true)
        #expect(Self.revert(Self.context(.allChanges(.committed)))?.isEnabled == true)
    }
    @Test func revertIsHiddenInAOneCommitScope() {
        #expect(Self.revert(Self.context(.commit)) == nil)
        // Even on a lossy name: a commit's hunks offer only Comment (the spec; spec over the old rule).
        #expect(Self.revert(Self.context(.commit, lossy: true)) == nil)
    }
    @Test func revertIsDisabledWithHideWhitespace() {
        #expect(Self.revert(Self.context(.allChanges(.uncommitted), hideWhitespace: true))?.disabledReason == "Turn off Hide Whitespace to edit")
    }
    @Test func revertIsDisabledInTheInlineView() {
        #expect(Self.revert(Self.context(.allChanges(.uncommitted), inline: true))?.disabledReason == LeoHunkActions.inlineReason)
    }
    @Test func revertOnALossyPathSaysSoEvenWhenStaged() {
        #expect(Self.revert(Self.context(.uncommitted(.staged), lossy: true))?.disabledReason == LeoHunkActions.lossyPathReason)
    }
}

struct LeoHunkActionsDiscardTests {
    @Test func aBufferWithUnsavedEditsCannotBeDiscarded() {
        #expect(LeoHunkActions.discardReason(isLossyPath: false, isBufferDirty: true) == "Save or undo your edits first")
    }

    @Test func aLossyNameIsRefusedBeforeTheBufferIsLookedAt() {
        #expect(LeoHunkActions.discardReason(isLossyPath: true, isBufferDirty: true) == LeoHunkActions.lossyPathReason)
    }

    @Test func aSavedFileWithAUsableNameCanBeDiscarded() {
        #expect(LeoHunkActions.discardReason(isLossyPath: false, isBufferDirty: false) == nil)
    }
}
