import Foundation
import LeoKit

/// One open image editor: what is drawn, the caption, and the export or send
/// in progress. It outlives its views, so it can be parked with its agent.
@MainActor final class LeoImageAnnotatorModel: ObservableObject {
    enum Origin: Equatable {
        /// An image in the thread.
        case thread
        /// The composer attachment being re-edited.
        case composer(fileID: UUID)
    }

    enum Action: Equatable { case addToMessage, send }

    enum Phase: Equatable {
        case editing
        case exporting
        case sending
        /// What went wrong, and the action that did.
        case failed(String, Action)
    }

    /// How the editor ended.
    enum Outcome: Equatable { case cancelled, addedToMessage, sent }

    struct Actions {
        let export: (ImageAnnotationAttachment) async throws -> ImageAnnotationExport
        /// Adds to the composer, or replaces the attachment being re-edited.
        let addToMessage: (ImageAnnotationExport, _ caption: String) -> Void
        let send: (ImageAnnotationExport, _ caption: String, _ refusal: String?) async throws -> Void
        /// Deletes an export that was cancelled before it went anywhere.
        let discardExport: (ImageAnnotationExport) -> Void
    }

    /// One export or send. The id tells its late result from a newer one's.
    private struct Attempt {
        let id = UUID()
        let task: Task<Outcome, any Error>
    }

    let source: ImageAnnotationSource
    let origin: Origin
    @Published private(set) var editing: ImageAnnotationEditing
    @Published var caption = ""
    @Published private(set) var phase = Phase.editing
    @Published var isConfirmingDiscard = false
    /// Called once, when the editor is done.
    var onFinish: (Outcome) -> Void = { _ in }
    private let actions: Actions
    /// The export or send in progress; nil once it ends or is cancelled.
    private var attempt: Attempt?

    init(attachment: ImageAnnotationAttachment, origin: Origin, actions: Actions) {
        source = attachment.source
        editing = ImageAnnotationEditing(annotation: attachment.annotation)
        self.origin = origin
        self.actions = actions
    }

    var isBusy: Bool { phase == .exporting || phase == .sending }
    var canFinish: Bool { !isBusy && editing.canFinish }
    /// A re-edited attachment only goes back where it came from.
    var offersSend: Bool { origin == .thread }

    func edit(_ change: (ImageAnnotationEditing) -> ImageAnnotationEditing) {
        guard !isBusy else { return }
        let changed = change(editing)
        if changed != editing { editing = changed }
    }

    /// Escape stops an export or send. Otherwise it ends text entry, then the
    /// selection, then the editor.
    func escape() {
        guard !isBusy else { return cancel() }
        guard let next = editing.escaping(newID: UUID()) else { return cancel() }
        editing = next
    }

    /// While busy, stops the export or send and goes back to editing.
    /// Otherwise leaves the editor, asking first when marks would be lost.
    func cancel() {
        guard !isBusy else { return stop() }
        if editing.hasUnsavedMarks {
            isConfirmingDiscard = true
        } else {
            onFinish(.cancelled)
        }
    }

    func discard() {
        isConfirmingDiscard = false
        guard !isBusy else { return }
        onFinish(.cancelled)
    }

    private func stop() {
        attempt?.task.cancel()
        attempt = nil
        phase = .editing
    }

    /// Add to Message, or Update for a re-edited attachment.
    func addToMessage() async {
        await finish(.addToMessage) { [self] export in
            actions.addToMessage(export, caption)
            return .addedToMessage
        }
    }

    /// `refusal` is why the agent can't take a message now, if it can't.
    func send(refusal: String?) async {
        guard offersSend else { return }
        await finish(.send) { [self] export in
            phase = .sending
            try await actions.send(export, caption, refusal)
            return .sent
        }
    }

    /// One at a time: only Cancel is on from the first press until this ends.
    /// Once cancelled, however it ends changes nothing here.
    private func finish(
        _ action: Action, deliver: @escaping @MainActor (ImageAnnotationExport) async throws -> Outcome
    ) async {
        guard canFinish else { return }
        editing = editing.committingText(newID: UUID())
        phase = .exporting
        let marked = ImageAnnotationAttachment(source: source, annotation: editing.annotation)
        let current = Attempt(task: Task { [actions] in
            let export = try await actions.export(marked)
            guard !Task.isCancelled else {
                actions.discardExport(export)
                throw CancellationError()
            }
            return try await deliver(export)
        })
        attempt = current
        let result = await current.task.result
        guard attempt?.id == current.id else { return }
        attempt = nil
        switch result {
        case .success(let outcome):
            phase = .editing
            onFinish(outcome)
        case .failure(let error):
            phase = .failed(Self.message(for: error, while: phase), action)
        }
    }

    /// A send that failed names itself, as the composer does. A refusal is
    /// already a full sentence, and so is a failed export.
    private static func message(for error: any Error, while phase: Phase) -> String {
        let reason = error.localizedDescription
        guard phase == .sending, !(error is LeoChatPaneModel.SendRefused) else { return reason }
        return "Couldn\u{2019}t send: \(reason)"
    }
}
