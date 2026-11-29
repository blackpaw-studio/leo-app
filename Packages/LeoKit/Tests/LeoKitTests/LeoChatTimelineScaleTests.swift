import Foundation
import Testing

@testable import LeoKit

struct LeoChatTimelineScaleTests {
    /// Wall-clock allowance for the whole run. It exists because the failure
    /// is a cost that only shows at scale: every live message used to rebuild
    /// a dictionary of the whole thread and re-sort it. The budget is far
    /// above what an in-place insert needs and far below that path.
    static let mergeBudget: Duration = .seconds(1)

    @Test func liveMessagesMergeIntoALongThreadWithoutResorting() {
        let base = LeoChatTimelineTests.base
        func message(_ index: Int, text: String = "") -> LeoChatMessage {
            LeoChatMessage(
                id: String(format: "m%06d", index), agent: "zeus", direction: .outbound, kind: .text,
                text: text.isEmpty ? "m\(index)" : text, ts: base.addingTimeInterval(TimeInterval(index)))
        }
        let history = 10_000
        let live = 500
        var timeline = LeoChatTimeline()
        timeline.mergePage(LeoChatPage(messages: (0..<history).map { message($0) }, hasMore: true))

        let started = ContinuousClock.now
        for index in history..<(history + live) { timeline.mergeLive(message(index), isFetching: false) }
        for index in stride(from: 0, to: history, by: history / live) {
            timeline.mergeLive(message(index, text: "edited"), isFetching: false)
        }
        let elapsed = ContinuousClock.now - started

        #expect(timeline.messages.count == history + live)
        #expect(zip(timeline.messages, timeline.messages.dropFirst()).allSatisfy { ($0.ts, $0.id) < ($1.ts, $1.id) })
        #expect(timeline.message(id: message(0).id)?.text == "edited")
        #expect(timeline.message(id: message(history - history / live).id)?.text == "edited")
        #expect(timeline.message(id: message(1).id)?.text == "m1")
        #expect(elapsed < Self.mergeBudget)
    }
}
