import Foundation
import LeoKit

/// What the floating review bar says, from the review's state: pure, so every state it can be in
/// is checked without a view.
struct LeoReviewBarModel: Equatable {
    var isVisible = false
    /// "2 comments", or "2 comments saved as drafts" while the machine is away.
    var summary = ""
    /// "+ 1 draft": boxes with words in them that are not in the review yet.
    var draftSuffix: String?
    var sendTitle = ""
    /// Why Send can't go, or what happened to the last one; nil when there is nothing to say.
    var statusLine: String?
    var showsCancelQueue = false
    var isSendEnabled = false
    /// The question Discard asks first.
    var discardPrompt = ""
    var canDiscard = false
    /// A notice (sent, not available, too long) the reviewer can close.
    var isStatusDismissable = false

    static let tooLongText = "Review too long, send in parts"

    static func draftsText(_ count: Int) -> String { count == 1 ? "1 draft" : "\(count) drafts" }

    /// What Discard asks: it clears the comments, the boxes with words in them, and the note.
    static func discardPrompt(commentCount: Int, draftCount: Int) -> String {
        switch (commentCount > 0, draftCount > 0) {
        case (true, true): "Discard \(commentsText(commentCount)) and \(draftsText(draftCount))?"
        case (true, false): "Discard \(commentsText(commentCount))?"
        case (false, true): "Discard \(draftsText(draftCount))?"
        case (false, false): "Discard the note?"
        }
    }

    /// "1 comment saved as a draft", "2 comments saved as drafts".
    static func savedAsDraftsText(_ count: Int) -> String { "\(commentsText(count)) saved as \(count == 1 ? "a draft" : "drafts")" }

    static func commentsText(_ count: Int) -> String { count == 1 ? "1 comment" : "\(count) comments" }

    init() {}

    init(
        commentCount: Int, draftCount: Int, hasNote: Bool, agent: String, offlineMachine: String?, status: LeoReviewSender.Status,
        isSendEnabled: Bool
    ) {
        let hasContent = commentCount > 0 || draftCount > 0 || hasNote
        isVisible = hasContent || status != .idle
        let comments = Self.commentsText(commentCount)
        let isKeptAsDrafts = offlineMachine != nil && commentCount > 0
        if isKeptAsDrafts {
            // Away, everything the reviewer wrote is kept as a draft: one count, not a count and a second one.
            summary = Self.savedAsDraftsText(commentCount + draftCount)
        } else {
            summary = commentCount == 0 && hasNote ? "Note" : comments
        }
        draftSuffix = draftCount > 0 && !isKeptAsDrafts ? "+ \(draftCount) draft" : nil
        sendTitle = "Send Review to \(agent)"
        self.isSendEnabled = isSendEnabled
        discardPrompt = Self.discardPrompt(commentCount: commentCount, draftCount: draftCount)
        canDiscard = commentCount > 0 || draftCount > 0 || hasNote
        showsCancelQueue = status == .queued
        switch status {
        case .sent(let agent):
            statusLine = "Sent to \(agent)"
            isStatusDismissable = true
        case .agentMissing(let agent):
            statusLine = "\(agent) isn't available"
            isStatusDismissable = true
        case .tooLong:
            statusLine = Self.tooLongText
            isStatusDismissable = true
        case .queued:
            statusLine = "Queued. Sends after \(offlineMachine ?? "the machine") reconnects"
        case .sending:
            statusLine = "Sending\u{2026}"
        case .idle:
            if let offlineMachine {
                statusLine = "Sends after \(offlineMachine) reconnects"
            } else if commentCount > 0 || hasNote, !isSendEnabled {
                // Something to send that can't go: it doesn't fit in one message.
                statusLine = Self.tooLongText
            }
        }
    }
}

extension LeoChangesModel {
    var reviewBar: LeoReviewBarModel {
        LeoReviewBarModel(
            commentCount: pendingComments.count, draftCount: draftCount, hasNote: draft.hasNote, agent: session.agent,
            offlineMachine: isOffline ? git.machineName : nil, status: sendStatus, isSendEnabled: isSendEnabled)
    }

    /// The bar's Discard: asks first, and clears the comments, note and any queued send only on a yes.
    @discardableResult
    func discardReview(confirming confirm: (String) async -> Bool) async -> Bool {
        guard await confirm(reviewBar.discardPrompt) else { return false }
        discardDrafts()
        return true
    }
}
