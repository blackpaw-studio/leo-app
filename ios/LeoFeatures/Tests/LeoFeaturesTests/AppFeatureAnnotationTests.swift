import ComposableArchitecture
import Foundation
import LeoKit
import Testing

@testable import LeoFeatures

/// A notification for another thread tapped while the annotation editor is
/// open: opening that thread would drop the marks, so it waits for the editor.
@MainActor
struct AppFeatureAnnotationTests {
    static let zeus = AgentRef(daemonID: PairedDaemon.dionysus.id, name: "zeus")
    static let hera = AgentRef(daemonID: PairedDaemon.dionysus.id, name: "hera")
    static let box = ImageMark.Shape.box(CGRect(x: 0.2, y: 0.2, width: 0.4, height: 0.4))
    struct Offline: Error, LocalizedError { var errorDescription: String? { "offline" } }

    /// Zeus's thread with the editor open.
    static func store(hasMarks: Bool, phase: ImageAnnotator.State.Phase = .editing) -> TestStoreOf<AppFeature> {
        var state = AppFeatureChatTests.connected()
        state.hasLoadedDaemons = true
        state.chats.filter = .all
        state.fleet.sessions[0].agents = [Agent(.make("zeus")), Agent(.make("hera"))]
        var thread = ChatThread.State(daemon: .dionysus, agent: "zeus", live: Agent(.make("zeus")))
        var editor = ImageAnnotator.State.make()
        if hasMarks { editor.editing = editor.editing.adding(box, id: UUID(0)) }
        editor.phase = phase
        thread.annotator = editor
        state.chat = thread
        let store = TestStore(initialState: state) { AppFeature() }
        store.exhaustivity = .off
        return store
    }

    @Test func withNothingToLoseTheOtherThreadOpensAtOnce() async {
        let store = Self.store(hasMarks: false)
        await store.send(.chatNotificationOpened(Self.hera))
        #expect(store.state.chat?.ref == Self.hera)
        #expect(store.state.chat?.annotator == nil)
        #expect(store.state.pendingChat == nil)
    }

    @Test func unsavedMarksAskBeforeTheOtherThreadOpens() async {
        let store = Self.store(hasMarks: true)
        await store.send(.chatNotificationOpened(Self.hera))
        #expect(store.state.chat?.ref == Self.zeus)
        #expect(store.state.chat?.annotator?.discardPrompt != nil)

        await store.send(\.chat.annotator.discardPrompt.discard)
        #expect(store.state.chat?.ref == Self.hera)
        #expect(store.state.pendingChat == nil)
    }

    @Test func keepEditingStaysAndForgetsTheNotification() async {
        let store = Self.store(hasMarks: true)
        await store.send(.chatNotificationOpened(Self.hera))
        await store.send(\.chat.annotator.discardPrompt.keepEditing)
        #expect(store.state.chat?.ref == Self.zeus)
        #expect(store.state.chat?.annotator?.discardPrompt == nil)
        #expect(store.state.chat?.annotator?.editing.annotation.marks.count == 1)
        #expect(store.state.pendingChat == nil)
    }

    @Test(arguments: [ImageAnnotator.State.Phase.exporting(.send), .sending])
    func aSendDoesNotHoldUpTheOtherThread(phase: ImageAnnotator.State.Phase) async {
        let store = Self.store(hasMarks: true, phase: phase)
        await store.send(.chatNotificationOpened(Self.hera))
        #expect(store.state.chat?.ref == Self.zeus)
        #expect(store.state.chat?.annotator?.discardPrompt != nil)

        await store.send(\.chat.annotator.discardPrompt.discard)
        #expect(store.state.chat?.ref == Self.hera)
        #expect(store.state.pendingChat == nil)
    }

    @Test func keepEditingLetsTheSendGoOn() async {
        let store = Self.store(hasMarks: true, phase: .sending)
        await store.send(.chatNotificationOpened(Self.hera))
        await store.send(\.chat.annotator.discardPrompt.keepEditing)
        #expect(store.state.chat?.annotator?.phase == .sending)
        #expect(store.state.pendingChat == nil)
    }

    @Test func aSendThatFinishesWhileAskingOpensTheOtherThread() async {
        let store = Self.store(hasMarks: true, phase: .sending)
        await store.send(.chatNotificationOpened(Self.hera))
        await store.send(\.chat.annotationSendResponse.success, .make("09", direction: .inbound, second: 9))
        #expect(store.state.chat?.ref == Self.hera)
        #expect(store.state.pendingChat == nil)
    }

    @Test func aSendThatFailsAsksInstead() async {
        let store = Self.store(hasMarks: true, phase: .sending)
        await store.send(.chatNotificationOpened(Self.hera))
        await store.send(\.chat.annotationSendResponse.failure, Offline())
        #expect(store.state.chat?.ref == Self.zeus)
        #expect(store.state.chat?.annotator?.phase == .failed(.send, "offline"))
        #expect(store.state.chat?.annotator?.discardPrompt != nil)
    }

    @Test func aNotificationForTheSameThreadLeavesTheEditorAlone() async {
        let store = Self.store(hasMarks: true)
        await store.send(.chatNotificationOpened(Self.zeus))
        #expect(store.state.chat?.annotator?.discardPrompt == nil)
        #expect(store.state.chat?.annotator?.editing.annotation.marks.count == 1)
        #expect(store.state.pendingChat == nil)
    }
}
