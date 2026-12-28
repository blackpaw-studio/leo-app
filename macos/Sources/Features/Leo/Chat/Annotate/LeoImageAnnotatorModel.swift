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

    /// Escape ends text entry, then the selection, then the editor.
    func escape() {
        guard !isBusy else { return }
        guard let next = editing.escaping(newID: UUID()) else { return cancel() }
        editing = next
    }

    /// Asks first when marks would be lost.
    func cancel() {
        guard !isBusy else { return }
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

    /// Add to Message, or Update for a re-edited attachment.
    func addToMessage() async {
        await finish(.addToMessage) { export in
            actions.addToMessage(export, caption)
            return .addedToMessage
        }
    }

    /// `refusal` is why the agent can't take a message now, if it can't.
    func send(refusal: String?) async {
        guard offersSend else { return }
        await finish(.send) { export in
            phase = .sending
            try await actions.send(export, caption, refusal)
            return .sent
        }
    }

    /// One at a time: everything is off from the first press until this ends.
    private func finish(_ action: Action, deliver: (ImageAnnotationExport) async throws -> Outcome) async {
        guard canFinish else { return }
        editing = editing.committingText(newID: UUID())
        phase = .exporting
        do {
            let marked = ImageAnnotationAttachment(source: source, annotation: editing.annotation)
            let outcome = try await deliver(try await actions.export(marked))
            phase = .editing
            onFinish(outcome)
        } catch {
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
