import Foundation

/// Whether a hunk's Revert shows, and whether it can be used.
public enum LeoHunkRevertAvailability: Sendable, Equatable {
    /// Not offered (one commit's hunks offer only Comment).
    case hidden
    /// Shown, greyed, with why.
    case disabled(String)
    case enabled
}

/// When the diff's new side can be edited, and when Revert works (spec, Editing in the diff and
/// Revert; plan decision 5; orchestrator decision 2). One small table so the hunk actions'
/// truth table can take it over whole.
public enum LeoDiffEditRule {
    /// What the diff shows: the facts the rule reads.
    public struct Context: Sendable, Equatable {
        public var scope: LeoDiffScope
        public var isInline: Bool
        public var hidesWhitespace: Bool
        /// The path (or its old path) was decoded with U+FFFD: git can't be given it.
        public var isLossyPath: Bool

        public init(scope: LeoDiffScope, isInline: Bool, hidesWhitespace: Bool, isLossyPath: Bool) {
            self.scope = scope
            self.isInline = isInline
            self.hidesWhitespace = hidesWhitespace
            self.isLossyPath = isLossyPath
        }
    }

    public static let lossyPathReason = "This file name can't be used with git from Leo"
    public static let commitReason = "A commit's version can't be edited"
    public static let inlineReason = "Switch to Side by Side to edit"
    public static let hideWhitespaceReason = "Turn off Hide Whitespace to edit"
    public static let unstageFirstReason = "Unstage first"
    public static let stageUnknownReason = "Can't tell whether this hunk is staged"

    /// Why the new side can't be edited (nor reverted into); nil when it can.
    public static func readOnlyReason(_ context: Context) -> String? {
        if context.isLossyPath { return lossyPathReason }
        if case .commit = context.scope { return commitReason }
        if context.isInline { return inlineReason }
        if context.hidesWhitespace { return hideWhitespaceReason }
        return nil
    }

    /// A hunk's Revert. It changes only the working tree, so in Uncommitted a staged or partly
    /// staged hunk is unstaged first, and one whose stage state isn't known (yet, or at all:
    /// `stageState` nil) stays disabled. Elsewhere `stageState` is nil and ignored.
    public static func revert(_ context: Context, stageState: LeoHunkStageState?) -> LeoHunkRevertAvailability {
        if case .commit = context.scope, !context.isLossyPath { return .hidden }
        if let reason = readOnlyReason(context) { return .disabled(reason) }
        guard context.scope == .uncommitted else { return .enabled }
        switch stageState {
        case .staged?, .partly?: return .disabled(unstageFirstReason)
        case nil: return .disabled(stageUnknownReason)
        case .unstaged?: return .enabled
        }
    }
}
