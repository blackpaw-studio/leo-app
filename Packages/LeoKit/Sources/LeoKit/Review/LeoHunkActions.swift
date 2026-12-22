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
        /// One turn: its versions are fixed, but a hunk can be reverted in the working file.
        case turn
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
    /// The Inline view is showing: its text is read-only, so a revert has nowhere to write.
    public let isInline: Bool
    /// In Uncommitted, the index couldn't be read: how much of a hunk is staged will not be told
    /// (as opposed to `.uncommitted(nil)`, which is still being worked out).
    public let isStageStateUnavailable: Bool

    public init(
        kind: Kind, offlineMachine: String?, isLossyPath: Bool, isBufferDirty: Bool, hidesWhitespace: Bool, hasWorkingFile: Bool,
        isInline: Bool = false, isStageStateUnavailable: Bool = false
    ) {
        self.kind = kind
        self.offlineMachine = offlineMachine
        self.isLossyPath = isLossyPath
        self.isBufferDirty = isBufferDirty
        self.hidesWhitespace = hidesWhitespace
        self.hasWorkingFile = hasWorkingFile
        self.isInline = isInline
        self.isStageStateUnavailable = isStageStateUnavailable
    }
}

/// Which actions a hunk header shows, in order, and which of them are enabled.
public enum LeoHunkActions {
    public static let lossyPathReason = "This file name can't be used with git from Leo"
    public static let hideWhitespaceReason = "Turn off Hide Whitespace to edit"
    public static let saveToStageReason = "Save to stage"
    public static let saveOrUndoFirstReason = "Save or undo your edits first"
    public static let saveToCommentReason = "Save to comment"
    public static let unstageFirstReason = "Unstage first"
    public static let checkingReason = "Checking this hunk\u{2026}"
    public static let noWorkingFileReason = "This file was deleted: there is nothing to revert into"
    public static let stageUnknownReason = "Can't tell whether this hunk is staged"
    public static let commitReason = "A commit's version can't be edited"
    public static let inlineReason = "Switch to Side by Side to edit"
    public static let turnReason = "A turn's version can't be edited"

    public static func offlineReason(_ machine: String) -> String { "\(machine) is offline" }

    /// Why a whole-file Discard can't run: nil when it can. A lossy name first, then a buffer with
    /// unsaved edits (Discard would take the disk's file, and the edits with it, unseen).
    public static func discardReason(isLossyPath: Bool, isBufferDirty: Bool) -> String? {
        if isLossyPath { return lossyPathReason }
        return isBufferDirty ? saveOrUndoFirstReason : nil
    }

    /// Why a comment can't be started: its line is numbered as git has the file, and a buffer with
    /// unsaved edits numbers its lines differently. Offline it still works (kept as a draft).
    public static func commentReason(isBufferDirty: Bool) -> String? {
        isBufferDirty ? saveToCommentReason : nil
    }

    /// The actions shown, in header order (Revert, Stage, Unstage, Comment). Comment needs a saved
    /// buffer, as Stage does, and otherwise works: offline it is kept as a draft. Everything that changes the file or the index is
    /// disabled, with the first reason that applies: offline, a lossy name, Hide Whitespace,
    /// then the action's own (a hunk not worked out yet, a dirty buffer, a staged hunk).
    public static func actions(for context: LeoHunkActionContext) -> [LeoHunkActionItem] {
        let comment = LeoHunkActionItem(action: .comment, disabledReason: commentReason(isBufferDirty: context.isBufferDirty))
        let shown: [LeoHunkAction]
        let isKnown: Bool
        switch context.kind {
        case .commit:
            return [comment]
        case .turn:
            isKnown = true
            shown = [.revert]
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

    /// Why the diff's new side can't take typing (nor a revert): nil when it can. A machine that is
    /// offline first, then lossy names, then one commit's or turn's version, the Inline view, and Hide Whitespace.
    public static func editReadOnlyReason(
        scope: LeoDiffScope, isInline: Bool, hidesWhitespace: Bool, isLossyPath: Bool, offlineMachine: String? = nil
    ) -> String? {
        if let offlineMachine { return offlineReason(offlineMachine) }
        if isLossyPath { return lossyPathReason }
        if case .commit = scope { return commitReason }
        if case .turn = scope { return turnReason }
        if isInline { return inlineReason }
        if hidesWhitespace { return hideWhitespaceReason }
        return nil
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
            if context.isInline { return inlineReason }
            if !context.hasWorkingFile { return noWorkingFileReason }
            if !isKnown { return context.isStageStateUnavailable ? stageUnknownReason : checkingReason }
            // Revert changes only the working tree; with part of the hunk in the index the two would disagree.
            if case .uncommitted(let state) = context.kind, state == .staged || state == .partly { return unstageFirstReason }
            return nil
        case .stage, .unstage:
            if !isKnown { return context.isStageStateUnavailable ? stageUnknownReason : checkingReason }
            return context.isBufferDirty ? saveToStageReason : nil
        case .comment:
            return nil
        }
    }
}
