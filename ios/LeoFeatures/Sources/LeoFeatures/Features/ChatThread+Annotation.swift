import ComposableArchitecture
import Foundation
import LeoKit

/// Annotated images: opening the editor and what its three ways out do.
extension ChatThread {
    func annotate(_ action: Action, state: inout State) -> Effect<Action> {
        switch action {
        case .annotateTapped(let attachment):
            guard state.annotator == nil, case .loaded(let url) = state.attachmentFiles[attachment.id],
                  let size = imageAnnotation.annotatablePixelSize(url) else { return .none }
            state.open(ImageAnnotator.State(
                source: ImageAnnotationSource(url: url, filename: attachment.filename),
                annotation: ImageAnnotation(pixelSize: size), origin: .thread
            ))
            return .none

        case .annotatedChipTapped(let id):
            // A send in flight is uploading this file, and clears it when done.
            guard state.annotator == nil, !state.composer.isSending,
                  let annotated = state.composer.attachments[id: id]?.annotated else { return .none }
            state.open(ImageAnnotator.State(source: annotated.source, annotation: annotated.annotation, origin: .composer(id)))
            return .none

        case .annotator(.presented(.delegate(.add(let export, let caption)))):
            state.composer.addAnnotated(ChatFile(id: uuid(), export: export), caption: caption)
            state.composerFocusRequests += 1
            state.closeAnnotator(.toThread)
            return .none

        case .annotator(.presented(.delegate(.update(let id, let export)))):
            let editor = state.annotator
            let replaced = state.composer.updateAnnotated(id, with: ChatFile(id: uuid(), export: export))
            state.composerFocusRequests += 1
            state.closeAnnotator(.toThread)
            return replaced.map { discardExports(of: [$0], state: state) } ?? discardReedited(editor, state: state)

        case .annotator(.presented(.delegate(.send(let export, let caption)))):
            let outgoing = Composer.Outgoing(
                text: caption.trimmingCharacters(in: .whitespacesAndNewlines), files: [ChatFile(id: uuid(), export: export)]
            )
            let deliver = delivery(outgoing, replyTo: nil, state: state)
            return .run { [imageAnnotation] send in
                let result = await Result { try await deliver() }
                // Try Again exports afresh, so this copy is done with either way.
                await imageAnnotation.discard(export.url)
                await send(.annotationSendResponse(result))
            }
            .cancellable(id: CancelID.annotationSend)

        case .annotator(.presented(.cancelTapped)):
            // The editor is back to editing; without a send this does nothing.
            return .cancel(id: CancelID.annotationSend)

        case .annotationSendResponse(.success(let message)):
            state.closeAnnotator(.toThread)
            state.mergeSent(message)
            return .none

        case .annotationSendResponse(.failure(let error)):
            state.annotator?.phase = .failed(.send, error.localizedDescription)
            return .none

        case .annotator(.presented(.delegate(.closed))), .annotator(.presented(.discardPrompt(.presented(.discard)))):
            let editor = state.annotator
            state.closeAnnotator(.toOrigin)
            return .merge(.cancel(id: CancelID.annotationSend), discardReedited(editor, state: state))

        default:
            return .none
        }
    }

    /// Deletes those exports of `files` nothing needs any more; whatever
    /// still does asks again when it is done.
    func discardExports(of files: [ChatFile], state: State) -> Effect<Action> {
        discard(files.filter { $0.annotated != nil && !state.isInUse($0.id) }.map(\.url))
    }

    /// Deletes the export a closed editor was opened on, if its attachment
    /// has left the composer meanwhile.
    private func discardReedited(_ editor: ImageAnnotator.State?, state: State) -> Effect<Action> {
        guard let editor, case .composer(let id) = editor.origin, !state.isInUse(id) else { return .none }
        return discard([editor.source.url])
    }

    private func discard(_ urls: [URL]) -> Effect<Action> {
        guard !urls.isEmpty else { return .none }
        return .run { [imageAnnotation] _ in
            for url in urls { await imageAnnotation.discard(url) }
        }
    }
}

extension ChatThread.State {
    fileprivate mutating func open(_ editor: ImageAnnotator.State) {
        annotatorExit = .toOrigin
        annotator = editor
    }

    /// Whether the draft, a send in flight or an open re-edit has the file.
    fileprivate func isInUse(_ id: ChatFile.ID) -> Bool {
        composer.attachments[id: id] != nil || composer.sending?.files.contains { $0.id == id } == true
            || annotator?.origin == .composer(id)
    }

    mutating func closeAnnotator(_ exit: ChatThread.AnnotatorExit) {
        annotatorExit = exit
        annotator = nil
    }
}
