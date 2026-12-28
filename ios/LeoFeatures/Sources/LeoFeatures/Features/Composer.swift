import ComposableArchitecture
import Foundation
import LeoKit

/// A chat thread's composer: text, picked attachments, and hold-to-record
/// voice notes (capped at ten minutes; a finished note joins the draft and
/// is sent at once unless a send is already in flight). The thread does the
/// sending, then clears what was sent.
@Reducer
public struct Composer {
    /// The longest voice note.
    public static let maximumRecording: Duration = .seconds(600)
    /// Anything shorter was a tap, not a recording.
    public static let minimumRecording: TimeInterval = 0.5

    public enum Recording: Equatable, Sendable {
        case idle
        /// Waiting for the microphone permission and the recorder.
        case requesting
        case recording(url: URL, startedAt: Date)
        /// Released; the recorder is finalizing the file.
        case finishing
    }

    public enum Hint: Equatable, Sendable {
        case failed(String)
        case holdToRecord
        case microphoneDenied
    }

    public struct Outgoing: Equatable, Sendable {
        public let text: String
        public let files: [ChatFile]

        /// What the agent reads: the text, or what was marked up when there is
        /// none and every file is an annotated image.
        var messageText: String {
            ImageAnnotationMessage.text(text, originals: files.map { $0.annotated?.source.filename })
        }
    }

    @ObservableState
    public struct State: Equatable {
        public var attachments: IdentifiedArrayOf<ChatFile> = []
        public var hint: Hint?
        public var recording: Recording = .idle
        /// The draft in flight; nil when nothing is sending.
        public var sending: Outgoing?
        public var text = ""

        public init() {}

        /// What the send button would send; nil when there is nothing.
        public var outgoing: Outgoing? {
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty || !attachments.isEmpty else { return nil }
            return Outgoing(text: trimmed, files: Array(attachments))
        }

        public var canSend: Bool { outgoing != nil && !isSending }
        public var isSending: Bool { sending != nil }
        public var isRecording: Bool { recording != .idle }

        /// Attaches a marked-up image after what is already in the draft.
        mutating func addAnnotated(_ file: ChatFile, caption: String) {
            attachments.append(file)
            text = ImageAnnotationMessage.appending(caption: caption, to: text)
            hint = nil
        }

        /// Puts a re-edited image where the old version was. The new id keeps
        /// a send in flight from clearing it. Returns the version replaced.
        mutating func updateAnnotated(_ id: ChatFile.ID, with file: ChatFile) -> ChatFile? {
            hint = nil
            guard let index = attachments.index(id: id) else {
                attachments.append(file)
                return nil
            }
            let old = attachments.remove(at: index)
            attachments.insert(file, at: index)
            return old
        }

        /// Starts sending the draft; nil when there is nothing to send or
        /// a send is already in flight.
        mutating func beginSend() -> Outgoing? {
            guard !isSending, let outgoing else { return nil }
            sending = outgoing
            return outgoing
        }

        /// After a successful send: clears what was sent, keeping text
        /// edited and files attached while it was in flight.
        mutating func finishSend() {
            guard let sent = sending else { return }
            let sentFiles = Set(sent.files.map(\.id))
            attachments.removeAll { sentFiles.contains($0.id) }
            if text.trimmingCharacters(in: .whitespacesAndNewlines) == sent.text { text = "" }
            hint = nil
            sending = nil
        }
    }

    public enum Action: BindableAction {
        case attachmentPicked(ChatFile)
        /// A pick that could not be attached (too large, unreadable); the reason is shown.
        case attachmentRejected(String)
        case binding(BindingAction<State>)
        case delegate(Delegate)
        /// A tap (not a hold) on the mic.
        case micTapped
        case recordButtonCancelled
        case recordButtonPressed
        case recordButtonReleased
        case recordingCapReached
        case recordingFailed(String)
        case recordingFinished(url: URL, duration: TimeInterval)
        case recordingPermissionDenied
        case recordingStarted(URL)
        case removeAttachmentTapped(ChatFile.ID)
        case sendButtonTapped

        @CasePathable
        public enum Delegate {
            /// An annotated image was taken out; its file may have no use now.
            case removed(ChatFile)
            case send(Outgoing)
        }
    }

    enum CancelID { case recording }

    @Dependency(\.audioRecorder) var audioRecorder
    @Dependency(\.continuousClock) var clock
    @Dependency(\.date.now) var now
    @Dependency(\.uuid) var uuid

    public init() {}

    public var body: some ReducerOf<Self> {
        BindingReducer()
        Reduce { state, action in
            switch action {
            case .attachmentPicked(let file):
                state.attachments.append(file)
                state.hint = nil
                return .none

            case .attachmentRejected(let reason):
                state.hint = .failed(reason)
                return .none

            case .binding(\.text):
                state.hint = nil
                return .none

            case .binding, .delegate:
                return .none

            case .micTapped:
                state.hint = .holdToRecord
                return .none

            case .recordButtonCancelled:
                guard state.recording != .idle else { return .none }
                state.recording = .idle
                let audioRecorder = audioRecorder
                return .concatenate(.cancel(id: CancelID.recording), .run { _ in await audioRecorder.cancel() })

            case .recordButtonPressed:
                guard state.recording == .idle, !state.isSending else { return .none }
                state.recording = .requesting
                state.hint = nil
                let url = Self.voiceNoteURL(uuid())
                return .run { [audioRecorder, clock] send in
                    guard await audioRecorder.requestPermission() else {
                        await send(.recordingPermissionDenied)
                        return
                    }
                    // Released while the permission prompt was up.
                    try Task.checkCancellation()
                    do {
                        try await audioRecorder.start(url)
                    } catch {
                        await send(.recordingFailed(error.localizedDescription))
                        return
                    }
                    await send(.recordingStarted(url))
                    try await clock.sleep(for: Self.maximumRecording)
                    await send(.recordingCapReached)
                }
                .cancellable(id: CancelID.recording, cancelInFlight: true)

            case .recordButtonReleased, .recordingCapReached:
                switch state.recording {
                case .requesting:
                    state.recording = .idle
                    return .cancel(id: CancelID.recording)
                case .recording(let url, _):
                    state.recording = .finishing
                    return .concatenate(
                        .cancel(id: CancelID.recording),
                        .run { [audioRecorder] send in
                            await send(.recordingFinished(url: url, duration: await audioRecorder.stop()))
                        }
                    )
                case .idle, .finishing:
                    return .none
                }

            case .recordingFailed(let reason):
                state.recording = .idle
                state.hint = .failed(reason)
                return .none

            case .recordingFinished(let url, let duration):
                state.recording = .idle
                guard duration >= Self.minimumRecording else {
                    state.hint = .holdToRecord
                    return .run { _ in try? FileManager.default.removeItem(at: url) }
                }
                let voice = ChatFile(id: uuid(), url: url, filename: String(localized: "Voice note.m4a"), mime: "audio/mp4", kind: .voice)
                state.attachments.append(voice)
                state.hint = nil
                guard let outgoing = state.beginSend() else { return .none }
                return .send(.delegate(.send(outgoing)))

            case .recordingPermissionDenied:
                state.recording = .idle
                state.hint = .microphoneDenied
                return .none

            case .recordingStarted(let url):
                // Released or cancelled while the recorder was starting.
                guard state.recording == .requesting else { return .run { [audioRecorder] _ in await audioRecorder.cancel() } }
                state.recording = .recording(url: url, startedAt: now)
                return .none

            case .removeAttachmentTapped(let id):
                guard let file = state.attachments.remove(id: id), file.annotated != nil else { return .none }
                return .send(.delegate(.removed(file)))

            case .sendButtonTapped:
                guard let outgoing = state.beginSend() else { return .none }
                return .send(.delegate(.send(outgoing)))
            }
        }
    }

    public static func voiceNoteURL(_ id: UUID) -> URL {
        URL.temporaryDirectory.appending(path: "voice-\(id.uuidString).m4a")
    }
}
