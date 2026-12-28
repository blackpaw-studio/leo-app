import Foundation
import LeoKit

extension LeoChatOutgoingFile {
    init(export: ImageAnnotationExport) {
        self.init(
            id: UUID(), url: export.url, filename: export.filename, mime: export.mime, isVoiceNote: false,
            annotated: export.attachment
        )
    }
}

/// Annotated images: into the composer's draft, or straight to the agent.
extension LeoChatPaneModel {
    /// A send the agent can't take now; `reason` is what the composer would say.
    struct SendRefused: LocalizedError, Equatable {
        let reason: String
        var errorDescription: String? { reason }
    }

    /// Adds a marked-up image to `agent`'s draft, with the editor's caption on
    /// a new line of its text.
    func addAnnotated(_ export: ImageAnnotationExport, caption: String, to agent: LeoAgentID) {
        dismissNotice()
        updateDraft(agent) {
            $0.files.append(LeoChatOutgoingFile(export: export))
            $0.text = ImageAnnotationMessage.appending(caption: caption, to: $0.text)
        }
    }

    /// Puts a re-edited image where the draft's file `id` was, or at the end
    /// if that file has gone. It gets a new id, so a send already carrying
    /// the old version can't clear this one.
    func replaceAnnotated(_ id: UUID, with export: ImageAnnotationExport, in agent: LeoAgentID) {
        let old = draft(for: agent).files.first { $0.id == id }
        let file = LeoChatOutgoingFile(export: export)
        updateDraft(agent) { draft in
            if let index = draft.files.firstIndex(where: { $0.id == id }) {
                draft.files[index] = file
            } else {
                draft.files.append(file)
            }
        }
        // A send already carrying the old version deletes it when it is done.
        guard let old, sending[agent]?.files.contains(where: { $0.id == id }) != true else { return }
        deleteOwnedFiles([old])
    }

    /// Sends one marked-up image on its own. The composer's draft, reply
    /// target and send in flight are left alone, and a refusal or failure is
    /// thrown rather than shown as the pane's notice.
    func sendAnnotated(
        _ export: ImageAnnotationExport, caption: String, to agent: LeoAgentID, refusal: String?
    ) async throws {
        if let refusal { throw SendRefused(reason: refusal) }
        let file = LeoChatOutgoingFile(export: export)
        let text = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        try await deliver(LeoChatOutgoing(text: text, files: [file], replyTo: nil), to: agent)
        deleteOwnedFiles([file])
    }

    // MARK: Export files

    private var annotationDirectory: URL { attachmentDirectory.appending(path: "annotated") }

    /// A folder for one editor's copy of the source and its export.
    func newAnnotationFolder() -> URL { annotationDirectory.appending(path: UUID().uuidString) }

    /// Only ever deletes inside Leo's own annotation folder.
    func deleteAnnotationFolder(_ folder: URL) {
        guard let folder = LeoChatPresentation.contained(folder, in: annotationDirectory) else { return }
        try? FileManager.default.removeItem(at: folder)
    }
}
