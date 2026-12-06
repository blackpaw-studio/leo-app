import Foundation

/// A per-hunk action on the review surface.
public enum LeoHunkAction: Sendable, Hashable {
    case revert, stage, unstage, comment
}

/// One action a hunk header shows, and why it can't be used right now (nil when it can).
public struct LeoHunkActionItem: Sendable, Equatable {
    public let action: LeoHunkAction
    public let disabledReason: String?

    public init(action: LeoHunkAction, disabledReason: String?) {
        self.action = action
        self.disabledReason = disabledReason
    }

    public var isEnabled: Bool { disabledReason == nil }
}

/// Everything the hunk header's actions depend on.
public struct LeoHunkActionContext: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        /// All changes, with the hunk's origin; nil while it isn't worked out.
        case allChanges(LeoHunkOrigin?)
        /// Uncommitted, with how much of the hunk is staged; nil while it isn't worked out.
        case uncommitted(LeoHunkStageState?)
        /// One commit: read-only.
        case commit
    }

    public let kind: Kind
    /// The machine's name while it is offline; nil while it is reachable.
    public let offlineMachine: String?
    /// The path decoded lossily (U+FFFD): git can't be told which file it is.
    public let isLossyPath: Bool
    /// The file's buffer has unsaved edits: git would stage the disk, not what is shown.
    public let isBufferDirty: Bool
    /// Hide Whitespace is on: the shown hunks are not the file's bytes.
    public let hidesWhitespace: Bool
    /// The working tree has the file (not deleted), so a revert has a text to go into.
    public let hasWorkingFile: Bool

    public init(
        kind: Kind, offlineMachine: String?, isLossyPath: Bool, isBufferDirty: Bool, hidesWhitespace: Bool, hasWorkingFile: Bool
    ) {
        self.kind = kind
        self.offlineMachine = offlineMachine
        self.isLossyPath = isLossyPath
        self.isBufferDirty = isBufferDirty
        self.hidesWhitespace = hidesWhitespace
        self.hasWorkingFile = hasWorkingFile
    }
}

/// Which actions a hunk header shows, in order, and which of them are enabled.
public enum LeoHunkActions {
    public static let lossyPathReason = "This file name can\u{2019}t be used with git from Leo"
    public static let hideWhitespaceReason = "Turn off Hide Whitespace to edit"
    public static let saveToStageReason = "Save to stage"
    public static let unstageFirstReason = "Unstage first"
    public static let checkingReason = "Checking this hunk\u{2026}"
    public static let noWorkingFileReason = "The file isn\u{2019}t in the working tree"

    public static func offlineReason(_ machine: String) -> String { "\(machine) is offline" }

    /// The actions shown, in header order (Revert, Stage, Unstage, Comment). Comment always
    /// works: offline it is kept as a draft. Everything that changes the file or the index is
    /// disabled, with the first reason that applies: offline, a lossy name, Hide Whitespace,
    /// then the action's own (a hunk not worked out yet, a dirty buffer, a staged hunk).
    public static func actions(for context: LeoHunkActionContext) -> [LeoHunkActionItem] {
        let comment = LeoHunkActionItem(action: .comment, disabledReason: nil)
        let shown: [LeoHunkAction]
        let isKnown: Bool
        switch context.kind {
        case .commit:
            return [comment]
        case .allChanges(let origin):
            isKnown = origin != nil
            shown = origin == .committed ? [.revert] : [.revert, .stage]
        case .uncommitted(let state):
            isKnown = state != nil
            switch state {
            case .staged: shown = [.revert, .unstage]
            case .partly: shown = [.revert, .stage, .unstage]
            case .unstaged, nil: shown = [.revert, .stage]
            }
        }
        let shared = sharedReason(context)
        return shown.map { action in
            LeoHunkActionItem(action: action, disabledReason: shared ?? ownReason(action, context: context, isKnown: isKnown))
        } + [comment]
    }

    /// What stops every action that writes: in precedence order.
    private static func sharedReason(_ context: LeoHunkActionContext) -> String? {
        if let machine = context.offlineMachine { return offlineReason(machine) }
        if context.isLossyPath { return lossyPathReason }
        if context.hidesWhitespace { return hideWhitespaceReason }
        return nil
    }

    private static func ownReason(_ action: LeoHunkAction, context: LeoHunkActionContext, isKnown: Bool) -> String? {
        switch action {
        case .revert:
            if !context.hasWorkingFile { return noWorkingFileReason }
            if !isKnown { return checkingReason }
            // Revert changes only the working tree; with part of the hunk in the index the two would disagree.
            if case .uncommitted(let state) = context.kind, state == .staged || state == .partly { return unstageFirstReason }
            return nil
        case .stage, .unstage:
            if !isKnown { return checkingReason }
            return context.isBufferDirty ? saveToStageReason : nil
        case .comment:
            return nil
        }
    }
}
