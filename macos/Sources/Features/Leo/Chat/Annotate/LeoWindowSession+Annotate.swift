import Foundation
import LeoKit

/// Opening the image editor, and what its buttons do.
extension LeoWindowSession {
    /// Annotates an image of the thread, from its thumbnail.
    func annotate(_ attachment: LeoChatAttachment, for agent: LeoAgentID, in chat: LeoChatPaneModel) {
        openAnnotator(for: agent, origin: .thread, in: chat) {
            guard let url = await chat.downloadedFile(attachment) else { return nil }
            return await Self.blankAnnotation(of: ImageAnnotationSource(url: url, filename: attachment.filename))
        }
    }

    /// Annotates the image open in the viewer.
    func annotate(_ document: LeoChatViewerDocument, for agent: LeoAgentID, in chat: LeoChatPaneModel) {
        openAnnotator(for: agent, origin: .thread, in: chat) {
            await Self.blankAnnotation(of: ImageAnnotationSource(url: document.url, filename: document.filename))
        }
    }

    /// Reopens an annotated attachment of the composer with its marks.
    func reopenAnnotated(_ file: LeoChatOutgoingFile, for agent: LeoAgentID, in chat: LeoChatPaneModel) {
        guard let annotated = file.annotated, !chat.isSending(agent) else { return }
        // Its own copy: a send from another window deletes the attachment's.
        let folder = chat.newAnnotationFolder()
        openAnnotator(for: agent, origin: .composer(fileID: file.id), in: chat, workingFolder: folder) {
            await Self.copy(annotated, into: folder)
        }
    }

    private func openAnnotator(
        for agent: LeoAgentID, origin: LeoImageAnnotatorModel.Origin, in chat: LeoChatPaneModel, workingFolder: URL? = nil,
        attachment: @escaping () async -> ImageAnnotationAttachment?
    ) {
        Task {
            await chatViewer.annotate(for: agent) {
                guard let attachment = await attachment() else {
                    chat.showNotice(ImageAnnotationExporter.Failure.unreadable.localizedDescription)
                    return nil
                }
                return makeAnnotator(attachment, for: agent, origin: origin, in: chat, workingFolder: workingFolder)
            }
            if chatViewer.editorOnScreen != nil { requestChatFocus() }
        }
    }

    private func makeAnnotator(
        _ attachment: ImageAnnotationAttachment, for agent: LeoAgentID, origin: LeoImageAnnotatorModel.Origin,
        in chat: LeoChatPaneModel, workingFolder: URL?
    ) -> LeoImageAnnotatorModel {
        let model = LeoImageAnnotatorModel(attachment: attachment, origin: origin, actions: .init(
            // A new folder every time, so nothing already uploading can change.
            export: { marked in
                let folder = chat.newAnnotationFolder()
                do {
                    return try await ImageAnnotationExporter.export(marked, into: folder, maximumBytes: chat.maximumUploadBytes)
                } catch {
                    chat.deleteAnnotationFolder(folder)
                    throw error
                }
            },
            addToMessage: { export, caption in
                switch origin {
                case .thread: chat.addAnnotated(export, caption: caption, to: agent)
                case .composer(let id): chat.replaceAnnotated(id, with: export, in: agent)
                }
            },
            send: { export, caption, refusal in
                do {
                    try await chat.sendAnnotated(export, caption: caption, to: agent, refusal: refusal)
                } catch {
                    // Trying again exports again.
                    chat.deleteAnnotationFolder(export.url.deletingLastPathComponent())
                    throw error
                }
            }))
        model.onFinish = { [weak self] _ in
            workingFolder.map(chat.deleteAnnotationFolder)
            // Back at the thread, the composer gets the keys. A viewer that
            // came back focuses itself, and another agent's chat is left alone.
            guard let self, chatViewer.isChatOnScreen(agent), chatViewer.shown == nil else { return }
            requestChatFocus()
        }
        return model
    }

    // MARK: Off the main thread

    private nonisolated static func blankAnnotation(of source: ImageAnnotationSource) async -> ImageAnnotationAttachment? {
        await Task.detached(priority: .userInitiated) {
            guard ImageAnnotationSource.isAnnotatable(source.url), let size = ImageAnnotationSource.pixelSize(source.url) else { return nil }
            return ImageAnnotationAttachment(source: source, annotation: ImageAnnotation(pixelSize: size))
        }.value
    }

    private nonisolated static func copy(
        _ annotated: ImageAnnotationAttachment, into folder: URL
    ) async -> ImageAnnotationAttachment? {
        await Task.detached(priority: .userInitiated) {
            let copy = folder.appending(path: "source")
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
                try FileManager.default.copyItem(at: annotated.source.url, to: copy)
            } catch {
                return nil
            }
            guard ImageAnnotationSource.isAnnotatable(copy) else { return nil }
            return ImageAnnotationAttachment(
                source: ImageAnnotationSource(url: copy, filename: annotated.source.filename), annotation: annotated.annotation)
        }.value
    }
}
