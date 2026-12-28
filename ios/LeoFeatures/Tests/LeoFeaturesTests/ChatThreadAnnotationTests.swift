import ComposableArchitecture
import Foundation
import LeoKit
import Testing

@testable import LeoFeatures

/// Annotated images in a thread: opening the editor, its three ways out, and
/// what the composer and the agent get.
@MainActor
struct ChatThreadAnnotationTests {
    static let picture = LeoChatAttachment(id: "att1", filename: "page.png", mime: "image/png", bytes: 3)
    static let size = CGSize(width: 100, height: 100)
    static let file = URL(filePath: "/cache/page.png")
    static let log = ChatFile(id: UUID(50), url: URL(filePath: "/tmp/log.txt"), filename: "log.txt", mime: "text/plain", kind: .file)
    static let export = ImageAnnotationExport.make(.make())

    struct Offline: Error, LocalizedError { var errorDescription: String? { "offline" } }

    static func annotated(_ id: Int, _ filename: String = "page.png") -> ChatFile {
        ChatFile(id: UUID(id), export: .make(.make(filename)))
    }

    /// Everything sent and deleted, in order.
    struct Traffic {
        let drafts = LockIsolated<[LeoChatDraft]>([])
        let uploads = LockIsolated<[String]>([])
        let discarded = LockIsolated<[URL]>([])
    }

    static func store(_ state: ChatThread.State, traffic: Traffic = Traffic(), sendFails: Bool = false) -> TestStoreOf<ChatThread> {
        TestStore(initialState: state) {
            ChatThread()
        } withDependencies: {
            ChatThreadTests.withSecrets(&$0)
            ChatThreadTests.withBackgroundTask(&$0, log: LockIsolated([]))
            $0.uuid = .incrementing
            $0.imageAnnotation.annotatablePixelSize = { $0 == file ? size : nil }
            $0.imageAnnotation.export = { attachment, _ in .make(attachment) }
            $0.imageAnnotation.discard = { url in traffic.discarded.withValue { $0.append(url) } }
            $0.chatClient.upload = { _, file in
                traffic.uploads.withValue { $0.append(file.filename) }
                return LeoChatAttachment(id: "up-\(file.filename)", filename: file.filename, mime: file.mime, bytes: 1)
            }
            $0.chatClient.send = { _, _, draft in
                traffic.drafts.withValue { $0.append(draft) }
                if sendFails { throw Offline() }
                return .make("09", draft.text, direction: .inbound, second: 9)
            }
        }
    }

    static func editing(marks: Int = 1, origin: ImageAnnotator.State.Origin = .thread, phase: ImageAnnotator.State.Phase = .editing) -> ChatThread.State {
        var state = ChatThreadTests.state()
        state.annotator = .make(marks: marks, origin: origin)
        state.annotator?.phase = phase
        return state
    }

    // MARK: Opening

    @Test func annotatingOpensALoadedImage() async {
        var state = ChatThreadTests.state()
        state.attachmentFiles["att1"] = .loaded(Self.file)
        let store = Self.store(state)
        await store.send(.annotateTapped(Self.picture)) {
            $0.annotator = ImageAnnotator.State(
                source: ImageAnnotationSource(url: Self.file, filename: "page.png"), annotation: ImageAnnotation(pixelSize: Self.size), origin: .thread
            )
        }
        // A second tap while the editor is coming up changes nothing.
        await store.send(.annotateTapped(Self.picture))
    }

    @Test func anImageThatIsNotLoadedOrNotAnnotatableDoesNotOpen() async {
        var state = ChatThreadTests.state()
        state.attachmentFiles["att1"] = .loading
        state.attachmentFiles["att2"] = .loaded(URL(filePath: "/cache/dance.gif"))
        let store = Self.store(state)
        await store.send(.annotateTapped(Self.picture))
        await store.send(.annotateTapped(LeoChatAttachment(id: "att2", filename: "dance.gif", mime: "image/gif", bytes: 3)))
    }

    @Test func aChipReopensWithItsMarks() async {
        var state = ChatThreadTests.state()
        state.composer.attachments = [Self.log, Self.annotated(1)]
        let store = Self.store(state)
        await store.send(.annotatedChipTapped(UUID(1))) { $0.annotator = .make(marks: 1, origin: .composer(UUID(1))) }
    }

    @Test func aChipCannotReopenWhileTheComposerIsSending() async {
        var state = ChatThreadTests.state()
        state.composer.attachments = [Self.annotated(1)]
        state.composer.sending = state.composer.outgoing
        let store = Self.store(state)
        await store.send(.annotatedChipTapped(UUID(1)))
    }

    // MARK: Leaving

    @Test func cancellingGoesBackToWhereItWasOpened() async {
        let store = Self.store(Self.editing(origin: .composer(UUID(1))))
        await store.send(\.annotator.cancelTapped)
        await store.receive(\.annotator.delegate.closed) { $0.annotator = nil }
        #expect(store.state.annotatorExit == .toOrigin)
    }

    @Test func discardingClosesTheEditor() async {
        var state = Self.editing()
        state.annotator?.discardPrompt = ImageAnnotator.discardPrompt
        let store = Self.store(state)
        await store.send(\.annotator.discardPrompt.discard) { $0.annotator = nil }
        #expect(store.state.annotatorExit == .toOrigin)
    }

    // MARK: Add and Update

    @Test func addingKeepsTheDraftAndAppendsTheCaption() async {
        var state = Self.editing()
        state.composer.text = "Two things"
        state.composer.attachments = [Self.log]
        let store = Self.store(state)
        await store.send(.annotator(.presented(.delegate(.add(Self.export, caption: "Too low"))))) {
            $0.annotator = nil
            $0.annotatorExit = .toThread
            $0.composerFocusRequests = 1
            $0.composer.text = "Two things\nToo low"
            $0.composer.attachments = [Self.log, ChatFile(id: UUID(0), export: Self.export)]
        }
    }

    @Test func updatingReplacesTheAttachmentInPlaceUnderANewID() async {
        let traffic = Traffic()
        var state = Self.editing(origin: .composer(UUID(1)))
        state.composer.text = "Look"
        state.composer.attachments = [Self.annotated(1), Self.log]
        let store = Self.store(state, traffic: traffic)
        await store.send(.annotator(.presented(.delegate(.update(UUID(1), Self.export))))) {
            $0.annotator = nil
            $0.annotatorExit = .toThread
            $0.composerFocusRequests = 1
            $0.composer.attachments = [ChatFile(id: UUID(0), export: Self.export), Self.log]
        }
        await store.finish()
        #expect(traffic.discarded.value == [Self.annotated(1).url])
    }

    @Test func updatingAnAttachmentThatIsGoneAppends() async {
        var state = Self.editing(origin: .composer(UUID(1)))
        state.composer.attachments = [Self.log]
        let store = Self.store(state)
        await store.send(.annotator(.presented(.delegate(.update(UUID(1), Self.export))))) {
            $0.annotator = nil
            $0.annotatorExit = .toThread
            $0.composerFocusRequests = 1
            $0.composer.attachments = [Self.log, ChatFile(id: UUID(0), export: Self.export)]
        }
    }

    // MARK: Direct send

    @Test(arguments: [("", "Marked up page.png"), ("  Too low ", "Too low")])
    func sendingLeavesTheComposerAlone(caption: String, text: String) async {
        let traffic = Traffic()
        var state = Self.editing(phase: .sending)
        state.messages = [.make("01", second: 1)]
        state.replyTo = "01"
        state.composer.text = "Unfinished"
        state.composer.attachments = [Self.log]
        // A composer send in flight doesn't stop it.
        state.composer.sending = state.composer.outgoing
        let store = Self.store(state, traffic: traffic)

        await store.send(.annotator(.presented(.delegate(.send(Self.export, caption: caption)))))
        await store.receive(\.annotationSendResponse.success) {
            $0.annotator = nil
            $0.annotatorExit = .toThread
            $0.messages.append(.make("09", text, direction: .inbound, second: 9))
        }
        await store.finish()
        #expect(traffic.uploads.value == ["page-annotated.png"])
        #expect(traffic.drafts.value == [LeoChatDraft(text: text, replyTo: nil, attachmentIDs: ["up-page-annotated.png"])])
        #expect(traffic.discarded.value == [Self.export.url])
    }

    @Test func aFailedSendKeepsTheMarksAndCaption() async {
        var state = Self.editing(phase: .sending)
        state.annotator?.caption = "Too low"
        state.composer.text = "Unfinished"
        let store = Self.store(state, sendFails: true)
        await store.send(.annotator(.presented(.delegate(.send(Self.export, caption: "Too low")))))
        await store.receive(\.annotationSendResponse.failure) { $0.annotator?.phase = .failed(.send, "offline") }
        #expect(store.state.annotator?.caption == "Too low")
        #expect(store.state.annotator?.editing.annotation.marks.count == 1)
    }

    enum Request: CaseIterable { case upload, send }

    /// A thread whose direct send is stuck in `request`.
    private static func stuck(
        in request: Request, gate: Gate, traffic: Traffic, isAsking: Bool = false
    ) async -> TestStoreOf<ChatThread> {
        var state = editing(phase: .sending)
        state.annotator?.caption = "Too low"
        // As a notification for another thread does.
        if isAsking { state.annotator?.discardPrompt = ImageAnnotator.discardPrompt }
        let store = store(state, traffic: traffic)
        let (upload, send) = (store.dependencies.chatClient.upload, store.dependencies.chatClient.send)
        store.dependencies.chatClient.upload = { connection, file in
            if request == .upload { await gate.wait() }
            return try await upload(connection, file)
        }
        store.dependencies.chatClient.send = { connection, agent, draft in
            if request == .send { await gate.wait() }
            return try await send(connection, agent, draft)
        }
        await store.send(.annotator(.presented(.delegate(.send(export, caption: "Too low")))))
        await gate.reached()
        return store
    }

    @Test(arguments: Request.allCases)
    func aCancelledSendThatFinishesLateChangesNothing(request: Request) async {
        let (gate, traffic) = (Gate(), Traffic())
        let store = await Self.stuck(in: request, gate: gate, traffic: traffic)
        await store.send(\.annotator.cancelTapped) { $0.annotator?.phase = .editing }
        gate.open()
        await store.finish()
        #expect(store.state.annotator?.caption == "Too low")
        #expect(store.state.annotator?.editing.annotation.marks.count == 1)
        #expect(traffic.drafts.value.count == (request == .upload ? 0 : 1), "a message not posted yet never is")
        #expect(traffic.discarded.value == [Self.export.url])
    }

    @Test func discardingWhileSendingStopsTheSend() async {
        let (gate, traffic) = (Gate(), Traffic())
        let store = await Self.stuck(in: .upload, gate: gate, traffic: traffic, isAsking: true)
        store.exhaustivity = .off
        await store.send(\.annotator.discardPrompt.discard)
        #expect(store.state.annotator == nil)
        gate.open()
        await store.finish()
        #expect(traffic.drafts.value.isEmpty)
        #expect(store.state.annotatorExit == .toOrigin)
    }

    // MARK: Deleting exports

    @Test func removingAnAnnotatedImageDeletesItsExportAndNothingOfTheUsers() async {
        let traffic = Traffic()
        var state = ChatThreadTests.state()
        state.composer.attachments = [Self.annotated(1), Self.log]
        let store = Self.store(state, traffic: traffic)
        store.exhaustivity = .off
        await store.send(\.composer.removeAttachmentTapped, UUID(1))
        await store.send(\.composer.removeAttachmentTapped, Self.log.id)
        await store.finish()
        #expect(store.state.composer.attachments.isEmpty)
        #expect(traffic.discarded.value == [Self.annotated(1).url])
    }

    @Test(arguments: [false, true])
    func anImageRemovedWhileItIsSendingIsDeletedWhenTheSendEnds(sendFails: Bool) async {
        let (gate, traffic) = (Gate(), Traffic())
        var state = ChatThreadTests.state()
        state.composer.attachments = [Self.annotated(1)]
        let store = Self.store(state, traffic: traffic, sendFails: sendFails)
        store.exhaustivity = .off
        let upload = store.dependencies.chatClient.upload
        store.dependencies.chatClient.upload = { connection, file in
            await gate.wait()
            return try await upload(connection, file)
        }
        await store.send(.composer(.sendButtonTapped))
        await gate.reached()
        await store.send(\.composer.removeAttachmentTapped, UUID(1))
        #expect(traffic.discarded.value.isEmpty)
        gate.open()
        await store.receive(\.sendResponse)
        await store.finish()
        #expect(traffic.discarded.value == [Self.annotated(1).url])
    }

    @Test func aFailedMessageKeepsItsImages() async {
        let traffic = Traffic()
        var state = ChatThreadTests.state()
        state.composer.attachments = [Self.annotated(1)]
        let store = Self.store(state, traffic: traffic, sendFails: true)
        store.exhaustivity = .off
        await store.send(.composer(.sendButtonTapped))
        await store.receive(\.sendResponse.failure)
        await store.finish()
        #expect(store.state.composer.attachments == [Self.annotated(1)])
        #expect(traffic.discarded.value.isEmpty)
    }

    @Test func anImageRemovedWhileItIsEditedAgainIsDeletedWhenTheEditorCloses() async {
        let traffic = Traffic()
        var state = Self.editing(origin: .composer(UUID(1)))
        state.composer.attachments = [Self.annotated(1)]
        let store = Self.store(state, traffic: traffic)
        store.exhaustivity = .off
        await store.send(\.composer.removeAttachmentTapped, UUID(1))
        await store.finish()
        #expect(traffic.discarded.value.isEmpty)

        await store.send(\.annotator.cancelTapped)
        await store.receive(\.annotator.delegate.closed)
        await store.finish()
        #expect(store.state.annotator == nil)
        #expect(traffic.discarded.value.map { $0.deletingLastPathComponent() } == [ImageAnnotationAttachment.make().source.url.deletingLastPathComponent()])
    }

    @Test func onlyAFolderAnExportMadeIsEverDeleted() async throws {
        let files = FileManager.default
        let root = URL.temporaryDirectory.appending(path: "discard-\(UUID().uuidString)")
        let own = URL.temporaryDirectory.appending(path: "annotated-\(UUID().uuidString)/annotated.png")
        // The user's: beside the exports, and in folders that only look like one.
        let others = [
            root.appending(path: "page.png"), root.appending(path: "annotated-\(UUID().uuidString)/page.png"),
            URL.temporaryDirectory.appending(path: "annotated-trip-\(UUID().uuidString)/page.png")
        ]
        defer { for url in others { try? files.removeItem(at: url.deletingLastPathComponent()) } }
        for url in [own] + others {
            try files.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data([1]).write(to: url)
        }
        for url in [own] + others { await ImageAnnotationClient.liveValue.discard(url) }
        #expect(!files.fileExists(atPath: own.deletingLastPathComponent().path))
        #expect(others.allSatisfy { files.fileExists(atPath: $0.path) })
    }

    // MARK: What the composer sends

    @Test func aMessageOfOnlyAnnotatedImagesSaysSo() async {
        let traffic = Traffic()
        var state = ChatThreadTests.state()
        state.composer.attachments = [Self.annotated(1), Self.annotated(2, "form.png")]
        let store = Self.store(state, traffic: traffic)
        store.exhaustivity = .off
        await store.send(.composer(.sendButtonTapped))
        await store.receive(\.sendResponse.success)
        await store.finish()
        #expect(traffic.drafts.value.map(\.text) == ["Marked up 2 images"])
        #expect(store.state.composer.attachments.isEmpty)
        #expect(traffic.discarded.value == [Self.annotated(1).url, Self.annotated(2, "form.png").url])
    }

    @Test func aMessageWithAnyOtherFileStaysAsTyped() {
        #expect(Composer.Outgoing(text: "", files: [Self.annotated(1), Self.log]).messageText == "")
        #expect(Composer.Outgoing(text: "Look", files: [Self.annotated(1)]).messageText == "Look")
        #expect(Composer.Outgoing(text: "", files: [Self.annotated(1)]).messageText == "Marked up page.png")
    }
}
