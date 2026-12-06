import Testing

@testable import LeoKit

/// When the diff's new side can be edited, and when a hunk's Revert shows and is enabled.
struct LeoDiffEditRuleTests {
    private static let editable = LeoDiffEditRule.Context(scope: .allChanges, isInline: false, hidesWhitespace: false, isLossyPath: false)

    private static func with(_ change: (inout LeoDiffEditRule.Context) -> Void) -> LeoDiffEditRule.Context {
        var context = editable
        change(&context)
        return context
    }

    @Test func editableInAllChangesAndUncommitted() {
        #expect(LeoDiffEditRule.readOnlyReason(Self.editable) == nil)
        #expect(LeoDiffEditRule.readOnlyReason(Self.with { $0.scope = .uncommitted }) == nil)
    }

    @Test func readOnlyInCommitScopeInlineHideWhitespaceAndLossyPaths() {
        #expect(LeoDiffEditRule.readOnlyReason(Self.with { $0.scope = .commit("abc1234") }) == LeoDiffEditRule.commitReason)
        #expect(LeoDiffEditRule.readOnlyReason(Self.with { $0.isInline = true }) == LeoDiffEditRule.inlineReason)
        #expect(LeoDiffEditRule.readOnlyReason(Self.with { $0.hidesWhitespace = true }) == "Turn off Hide Whitespace to edit")
        #expect(LeoDiffEditRule.readOnlyReason(Self.with { $0.isLossyPath = true }) == "This file name can't be used with git from Leo")
    }

    @Test func lossyPathWinsOverEveryOtherReason() {
        let context = Self.with {
            $0.isLossyPath = true
            $0.hidesWhitespace = true
            $0.isInline = true
        }
        #expect(LeoDiffEditRule.readOnlyReason(context) == LeoDiffEditRule.lossyPathReason)
    }

    @Test func revertTruthTable() {
        // Uncommitted hunks: staged or partly staged must be unstaged first.
        let uncommitted = Self.with { $0.scope = .uncommitted }
        #expect(LeoDiffEditRule.revert(uncommitted, stageState: .unstaged) == .enabled)
        // Fail closed: a stage state not yet (or never) known might be staged.
        #expect(LeoDiffEditRule.revert(uncommitted, stageState: nil) == .disabled("Can't tell whether this hunk is staged"))
        #expect(LeoDiffEditRule.revert(uncommitted, stageState: .staged) == .disabled("Unstage first"))
        #expect(LeoDiffEditRule.revert(uncommitted, stageState: .partly) == .disabled("Unstage first"))
        // All changes: no stage state.
        #expect(LeoDiffEditRule.revert(Self.editable, stageState: nil) == .enabled)
        // One commit: hunks offer only Comment.
        #expect(LeoDiffEditRule.revert(Self.with { $0.scope = .commit("abc1234") }, stageState: nil) == .hidden)
        // Read-only views disable it, with the reason.
        #expect(LeoDiffEditRule.revert(Self.with { $0.hidesWhitespace = true }, stageState: nil) == .disabled("Turn off Hide Whitespace to edit"))
        #expect(LeoDiffEditRule.revert(Self.with { $0.isInline = true }, stageState: nil) == .disabled(LeoDiffEditRule.inlineReason))
        #expect(LeoDiffEditRule.revert(Self.with { $0.isLossyPath = true }, stageState: .staged) == .disabled(LeoDiffEditRule.lossyPathReason))
    }
}
