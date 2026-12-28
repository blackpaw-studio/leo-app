import ComposableArchitecture
import Foundation
import LeoKit

/// The image annotation editor: marks, an optional caption, and the ways out.
/// It exports the marked-up image itself; the thread that opened it attaches,
/// replaces or sends the result.
@Reducer
public struct ImageAnnotator {
    /// The two finishing buttons. `add` reads Update for a composer attachment.
    public enum Finish: Equatable, Sendable { case add, send }

    @ObservableState
    public struct State: Equatable {
        public enum Origin: Equatable, Sendable {
            /// An image in the thread, from its thumbnail or the image viewer.
            case thread
            /// An annotated attachment waiting in the composer.
            case composer(ChatFile.ID)
        }

        public enum Phase: Equatable, Sendable {
            case editing
            case exporting(Finish)
            case sending
            /// The button that failed, and why. Everything is kept.
            case failed(Finish, String)
        }

        public let source: ImageAnnotationSource
        public let origin: Origin
        public var editing: ImageAnnotationEditing
        public var caption = ""
        public var phase = Phase.editing
        @Presents public var discardPrompt: AlertState<Action.DiscardPrompt>?

        public init(source: ImageAnnotationSource, annotation: ImageAnnotation, origin: Origin) {
            self.source = source
            self.origin = origin
            editing = ImageAnnotationEditing(annotation: annotation)
        }

        /// An export or a send is running: the marks can't change until it
        /// ends or is cancelled.
        public var isBusy: Bool {
            switch phase {
            case .exporting, .sending: true
            case .editing, .failed: false
            }
        }

        public var canFinish: Bool { !isBusy && editing.canFinish }
        /// Send and its caption; a composer attachment goes out with its message.
        public var offersSend: Bool { origin == .thread }

        var attachment: ImageAnnotationAttachment {
            ImageAnnotationAttachment(source: source, annotation: editing.annotation)
        }

        /// Asks before losing marks, a send in flight or not. Returns whether
        /// the editor can close now.
        mutating func requestLeave() -> Bool {
            guard discardPrompt == nil else { return false }
            // Nothing to lose, but an Update still exporting is about to close it.
            guard editing.hasUnsavedMarks else { return !isBusy }
            discardPrompt = ImageAnnotator.discardPrompt
            return false
        }
    }

    /// One change to the marks, the tool or the text being typed. Points are
    /// image-normalized.
    public enum Edit: Equatable, Sendable {
        case beginText(at: CGPoint)
        case clearAll
        case color(ImageAnnotationColor)
        case commitText
        case deleteSelection
        case draw(ImageMark.Shape)
        case editText(ImageMark.ID)
        case moveSelection(by: CGVector)
        case redo
        /// `tolerance` is in image pixels.
        case select(at: CGPoint, tolerance: CGFloat)
        case tool(ImageAnnotationTool)
        case type(String)
        case undo

        public func applied(to editing: ImageAnnotationEditing, newID: () -> UUID) -> ImageAnnotationEditing {
            switch self {
            case .beginText(let point): editing.beginningText(at: point)
            case .clearAll: editing.clearingAll()
            case .color(let color): editing.picking(color)
            case .commitText: editing.committingText(newID: newID())
            case .deleteSelection: editing.deletingSelection()
            case .draw(let shape): editing.adding(shape, id: newID())
            case .editText(let id): editing.editingText(of: id)
            case .moveSelection(let vector): editing.movingSelection(by: vector)
            case .redo: editing.redoing()
            case .select(let point, let tolerance): editing.selecting(at: point, tolerance: tolerance)
            case .tool(let tool): editing.picking(tool)
            case .type(let text): editing.typing(text)
            case .undo: editing.undoing()
            }
        }
    }

    public enum Action: BindableAction {
        /// Add to Message, or Update for a composer attachment.
        case addTapped
        case binding(BindingAction<State>)
        /// Close: while busy, stops the export or send and goes back to editing.
        case cancelTapped
        case delegate(Delegate)
        case discardPrompt(PresentationAction<DiscardPrompt>)
        case edit(Edit)
        case exportResponse(Finish, Result<ImageAnnotationExport, any Error>)
        case sendTapped

        @CasePathable
        public enum Delegate {
            case add(ImageAnnotationExport, caption: String)
            case closed
            case send(ImageAnnotationExport, caption: String)
            case update(ChatFile.ID, ImageAnnotationExport)
        }

        @CasePathable
        public enum DiscardPrompt: Equatable, Sendable { case discard, keepEditing }
    }

    enum CancelID { case export }

    @Dependency(\.imageAnnotation) var imageAnnotation
    @Dependency(\.uuid) var uuid

    public init() {}

    public var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .addTapped:
                return finish(.add, state: &state)

            case .binding, .delegate, .discardPrompt:
                return .none

            case .cancelTapped:
                guard !state.isBusy else {
                    // The thread stops the send itself, on this same action.
                    state.phase = .editing
                    return .cancel(id: CancelID.export)
                }
                return state.requestLeave() ? .send(.delegate(.closed)) : .none

            case .edit(let edit):
                guard !state.isBusy else { return .none }
                state.editing = edit.applied(to: state.editing) { uuid() }
                return .none

            case .exportResponse(let finish, .failure(let error)):
                state.phase = .failed(finish, error.localizedDescription)
                return .none

            case .exportResponse(.add, .success(let export)):
                state.phase = .editing
                switch state.origin {
                case .thread: return .send(.delegate(.add(export, caption: state.caption)))
                case .composer(let id): return .send(.delegate(.update(id, export)))
                }

            case .exportResponse(.send, .success(let export)):
                state.phase = .sending
                return .send(.delegate(.send(export, caption: state.caption)))

            case .sendTapped:
                guard state.offersSend else { return .none }
                return finish(.send, state: &state)
            }
        }
        .ifLet(\.$discardPrompt, action: \.discardPrompt)
    }

    /// Exports the marks, the text still being typed included. The one busy
    /// phase makes a second tap do nothing.
    private func finish(_ finish: Finish, state: inout State) -> Effect<Action> {
        guard state.canFinish else { return .none }
        state.editing = state.editing.committingText(newID: uuid())
        state.phase = .exporting(finish)
        let (attachment, id) = (state.attachment, uuid())
        return .run { [imageAnnotation] send in
            let result = await Result { try await imageAnnotation.export(attachment, id) }
            // Cancelled while it was drawing: nobody is going to use the file.
            if Task.isCancelled, case .success(let export) = result { await imageAnnotation.discard(export.url) }
            await send(.exportResponse(finish, result))
        }
        .cancellable(id: CancelID.export)
    }

    static let discardPrompt = AlertState<Action.DiscardPrompt> {
        TextState("Discard Marks?")
    } actions: {
        ButtonState(role: .destructive, action: .discard) { TextState("Discard") }
        ButtonState(role: .cancel, action: .keepEditing) { TextState("Keep Editing") }
    } message: {
        TextState("What you drew on this image will be lost.")
    }
}
