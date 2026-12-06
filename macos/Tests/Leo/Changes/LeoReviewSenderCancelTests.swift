import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

@MainActor
struct LeoReviewSenderCancelTests {
    private let target = LeoAgentTarget(machineID: "local", machineName: "This Mac", agent: "alfred")

    @MainActor private final class Rig {
        var results: [LeoAgentSendResult]
        private(set) var texts: [String] = []
        var payload: LeoReviewPayload?
        var gate: LeoDiffGate?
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
                didSend: { _, _ in },
                queuedChanged: { [unowned self] in self.queuedChanges.append($0) },
                connection: connection.eraseToAnyPublisher(), isQueued: queued)
        }

        private func send(_ text: String) async -> LeoAgentSendResult {
            texts.append(text)
            let gate = gate
            await gate?.wait()
            return results.isEmpty ? .agentMissing(LeoAgentTarget(machineID: "x", machineName: "x", agent: "x")) : results.removeFirst()
        }
    }

    private func payload(_ body: String) -> LeoReviewPayload {
        LeoReviewPayload(
            comments: [LeoReviewComment(path: "a.swift", side: .new, line: 1, lineText: "x", body: body)], note: "",
            scope: .allChanges, base: "main")
    }

    @Test func cancelWhileSendingStopsAnUnreachableResultFromRequeueing() async {
        let rig = Rig(results: [.unreachable(target, text: "t")], payload: payload("one"))
        let gate = LeoDiffGate()
        rig.gate = gate

        let sending = Task { await rig.sender.sendReview() }
        await leoWaitUntil { rig.sender.status == .sending && rig.texts.count == 1 }
        rig.sender.cancelQueue()
        await gate.open()
        await sending.value

        #expect(rig.sender.status == .idle)
        #expect(rig.queuedChanges.isEmpty)
    }

    @Test func cancelWhileSendingStillReportsADeliveredReview() async {
        let rig = Rig(results: [.sent(target)], payload: payload("one"))
        let gate = LeoDiffGate()
        rig.gate = gate

        let sending = Task { await rig.sender.sendReview() }
        await leoWaitUntil { rig.sender.status == .sending && rig.texts.count == 1 }
        rig.sender.cancelQueue()
        await gate.open()
        await sending.value

        #expect(rig.sender.status == .sent(agent: "alfred"))
    }

    @Test func aCancelDoesNotOutliveItsSend() async {
        let rig = Rig(results: [.unreachable(target, text: "t"), .unreachable(target, text: "t")], payload: payload("one"))
        let gate = LeoDiffGate()
        rig.gate = gate
        let sending = Task { await rig.sender.sendReview() }
        await leoWaitUntil { rig.sender.status == .sending && rig.texts.count == 1 }
        rig.sender.cancelQueue()
        await gate.open()
        await sending.value
        #expect(rig.sender.status == .idle)

        // The next send is a new one: this time the machine being away queues it.
        await rig.sender.sendReview()

        #expect(rig.sender.status == .queued)
        #expect(rig.queuedChanges == [true])
    }

    @Test func aQueuedReviewWithNothingLeftToSendLeavesTheQueue() async {
        let rig = Rig(results: [.unreachable(target, text: "t")], payload: payload("one"))
        rig.connection.send(false)
        await rig.sender.sendReview()
        #expect(rig.sender.status == .queued)
        // Discard emptied the drafts.
        rig.payload = nil

        await rig.sender.sendReview()

        #expect(rig.sender.status == .idle)
        #expect(rig.queuedChanges == [true, false])
        #expect(rig.texts.count == 1)
    }
}
