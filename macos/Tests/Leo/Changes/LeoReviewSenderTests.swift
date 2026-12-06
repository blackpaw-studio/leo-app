import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

@MainActor
struct LeoReviewSenderTests {
    private let target = LeoAgentTarget(machineID: "local", machineName: "This Mac", agent: "alfred")

    @MainActor private final class Rig {
        var results: [LeoAgentSendResult]
        private(set) var texts: [String] = []
        var payload: LeoReviewPayload?
        private(set) var sentIDs: [Set<UUID>] = []
        private(set) var queuedChanges: [Bool] = []
        let connection = CurrentValueSubject<Bool, Never>(true)
        private(set) var sender: LeoReviewSender!

        init(results: [LeoAgentSendResult], payload: LeoReviewPayload?, queued: Bool = false) {
            self.results = results
            self.payload = payload
            sender = LeoReviewSender(
                agent: "alfred",
                send: { [unowned self] text in await self.send(text) },
                payload: { [unowned self] in self.payload },
                didSend: { [unowned self] comments, _ in self.sentIDs.append(Set(comments.map(\.id))) },
                queuedChanged: { [unowned self] in self.queuedChanges.append($0) },
                connection: connection.eraseToAnyPublisher(), isQueued: queued)
        }

        private func send(_ text: String) -> LeoAgentSendResult {
            texts.append(text)
            return results.isEmpty ? .agentMissing(LeoAgentTarget(machineID: "x", machineName: "x", agent: "x")) : results.removeFirst()
        }
    }

    private func payload(_ bodies: String...) -> LeoReviewPayload {
        LeoReviewPayload(
            comments: bodies.enumerated().map {
                LeoReviewComment(path: "a.swift", side: .new, line: $0.offset + 1, lineText: "x", body: $0.element)
            },
            note: "", scope: .allChanges, base: "main")
    }

    @Test func sentClearsDraftsAndPostsTheNotice() async {
        let sent = payload("one", "two")
        let rig = Rig(results: [.sent(target)], payload: sent)

        await rig.sender.sendReview()

        #expect(rig.texts.count == 1)
        #expect(rig.texts.first?.hasPrefix("Review of your changes (All changes vs main, 1 file, 2 comments):") == true)
        #expect(rig.sentIDs == [Set(sent.comments.map(\.id))])
        #expect(rig.sender.status == .sent(agent: "alfred"))
        #expect(rig.queuedChanges.isEmpty)
    }

    @Test func unreachableQueuesThenSendsOnReconnect() async {
        let rig = Rig(results: [.unreachable(target, text: "t"), .sent(target)], payload: payload("one"))
        rig.connection.send(false)

        await rig.sender.sendReview()
        #expect(rig.sender.status == .queued)
        #expect(rig.queuedChanges == [true])
        #expect(rig.sentIDs.isEmpty)

        rig.connection.send(true)
        await leoWaitUntil { rig.sender.status == .sent(agent: "alfred") }

        #expect(rig.texts.count == 2)
        #expect(rig.texts.first == rig.texts.last)
        #expect(rig.sentIDs.count == 1)
        #expect(rig.queuedChanges == [true, false])
    }

    @Test func unauthorizedQueuesLikeUnreachable() async {
        let rig = Rig(results: [.unauthorized(target, text: "t")], payload: payload("one"))

        await rig.sender.sendReview()

        #expect(rig.sender.status == .queued)
        #expect(rig.sentIDs.isEmpty)
    }

    @Test func aQueuedReviewDoesNotResendWhileTheConnectionStaysUp() async {
        let rig = Rig(results: [.unreachable(target, text: "t")], payload: payload("one"))

        await rig.sender.sendReview()
        await rig.sender.settle()
        let connections = rig.sender.connectionsHandled
        rig.connection.send(true)  // the same value again: no new connection
        await rig.sender.settle()

        #expect(rig.sender.connectionsHandled == connections, "a repeated 'connected' is not a connection")
        #expect(rig.texts.count == 1)
        #expect(rig.sender.status == .queued)
    }

    @Test func aStillUnreachableAutoSendStaysQueuedForTheNextReconnect() async {
        let rig = Rig(results: [.unreachable(target, text: "t"), .unreachable(target, text: "t"), .sent(target)], payload: payload("one"))
        rig.connection.send(false)
        await rig.sender.sendReview()

        rig.connection.send(true)
        await leoWaitUntil { rig.texts.count == 2 }
        await leoWaitUntil { rig.sender.status == .queued }
        rig.connection.send(false)
        rig.connection.send(true)
        await leoWaitUntil { rig.sender.status == .sent(agent: "alfred") }

        #expect(rig.texts.count == 3)
        #expect(rig.sentIDs.count == 1)
    }

    @Test func cancelStopsAutoSend() async {
        let rig = Rig(results: [.unreachable(target, text: "t"), .sent(target)], payload: payload("one"))
        rig.connection.send(false)
        await rig.sender.sendReview()

        rig.sender.cancelQueue()
        await rig.sender.settle()
        let connections = rig.sender.connectionsHandled
        rig.connection.send(true)
        await rig.sender.settle()

        #expect(rig.sender.connectionsHandled == connections + 1, "the machine did connect; the cancelled review was left alone")
        #expect(rig.sender.status == .idle)
        #expect(rig.texts.count == 1)
        #expect(rig.queuedChanges == [true, false])
    }

    @Test func agentMissingKeepsDraftsAndReportsIt() async {
        let rig = Rig(results: [.agentMissing(target)], payload: payload("one"))

        await rig.sender.sendReview()

        #expect(rig.sender.status == .agentMissing(agent: "alfred"))
        #expect(rig.sentIDs.isEmpty)
        #expect(rig.queuedChanges.isEmpty)
    }

    @Test func aQueuedReviewThatTurnsOutMissingLeavesTheQueue() async {
        let rig = Rig(results: [.unreachable(target, text: "t"), .agentMissing(target)], payload: payload("one"))
        rig.connection.send(false)
        await rig.sender.sendReview()

        rig.connection.send(true)
        await leoWaitUntil { rig.sender.status == .agentMissing(agent: "alfred") }

        #expect(rig.queuedChanges == [true, false])
        #expect(rig.sentIDs.isEmpty)
    }

    @Test func tooLongDisablesSend() async {
        let rig = Rig(results: [.sent(target)], payload: payload(String(repeating: "x", count: LeoReviewMessage.limitBytes + 1)))

        #expect(!rig.sender.isSendEnabled)
        await rig.sender.sendReview()

        #expect(rig.texts.isEmpty)
        #expect(rig.sender.status == .tooLong)
    }

    @Test func aQueuedReviewThatIsTooLongLeavesTheQueue() async {
        let rig = Rig(
            results: [.sent(target)], payload: payload(String(repeating: "x", count: LeoReviewMessage.limitBytes + 1)), queued: true)

        await rig.sender.settle()

        #expect(rig.sender.status == .tooLong, "shown as too long, not left waiting")
        #expect(rig.queuedChanges == [false], "so a restart does not hold it queued again")
        #expect(rig.texts.isEmpty)
    }

    @Test func withNoCommentsAndNoNoteThereIsNothingToSend() async {
        let rig = Rig(results: [.sent(target)], payload: LeoReviewPayload(comments: [], note: "", scope: .allChanges, base: "main"))

        #expect(!rig.sender.isSendEnabled)
        await rig.sender.sendReview()
        #expect(rig.texts.isEmpty)
    }

    @Test func aQueueRestoredFromDiskSendsAsSoonAsTheMachineIsConnected() async {
        let rig = Rig(results: [.sent(target)], payload: payload("one"), queued: true)

        await leoWaitUntil { rig.sender.status == .sent(agent: "alfred") }

        #expect(rig.texts.count == 1)
    }

    @Test func aSecondSendWhileOneIsInFlightIsIgnored() async {
        let rig = Rig(results: [.sent(target), .sent(target)], payload: payload("one"))

        async let first: Void = rig.sender.sendReview()
        async let second: Void = rig.sender.sendReview()
        _ = await (first, second)

        #expect(rig.texts.count == 1)
    }
}
