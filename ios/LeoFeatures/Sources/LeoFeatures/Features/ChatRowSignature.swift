import Foundation
import LeoKit

/// Everything a transcript row renders from, so the thread reconfigures a
/// row only when something it shows changed.
public struct ChatRowSignature: Equatable {
    let item: LeoChatTranscript.Item
    let spacing: Double
    let isAnswering: Bool
    let draft: LeoChatAskDraft?
    let questionsDraft: LeoChatQuestionsDraft?
    let questionsError: String?
    let files: [String: ChatThread.AttachmentFile]
    let playingAttachmentID: String?

    /// One signature per row, keyed by row id.
    public static func signatures(
        items: [LeoChatTranscript.Item], spacing: [String: Double], state: ChatThread.State, playingAttachmentID: String?
    ) -> [String: ChatRowSignature] {
        Dictionary(uniqueKeysWithValues: items.map { item in
            let id = item.id
            return (id, ChatRowSignature(item: item, spacing: spacing[id] ?? 0, state: state, playingAttachmentID: playingAttachmentID))
        })
    }

    /// Rows to reconfigure: new rows and rows whose signature differs.
    public static func changedIDs(previous: [String: ChatRowSignature], current: [String: ChatRowSignature]) -> Set<String> {
        Set(current.compactMap { id, signature in previous[id] == signature ? nil : id })
    }
}

extension ChatRowSignature {
    init(item: LeoChatTranscript.Item, spacing: Double, state: ChatThread.State, playingAttachmentID: String?) {
        let id = item.id
        var files: [String: ChatThread.AttachmentFile] = [:]
        var playing: String?
        if case .message(let message, _) = item {
            for attachment in message.attachments {
                files[attachment.id] = state.attachmentFiles[attachment.id]
                if attachment.id == playingAttachmentID { playing = playingAttachmentID }
            }
        }
        self.init(
            item: item, spacing: spacing, isAnswering: state.answering.contains(id), draft: state.askDrafts[id],
            questionsDraft: state.questionsDrafts[id], questionsError: state.questionsErrors[id], files: files,
            playingAttachmentID: playing
        )
    }
}
