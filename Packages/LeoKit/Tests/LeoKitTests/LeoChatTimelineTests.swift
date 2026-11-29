import Foundation
import Testing

@testable import LeoKit

struct LeoChatTimelineTests {
    static let base = Date(timeIntervalSince1970: 1_800_000_000)

    static func message(_ id: String, at offset: TimeInterval, text: String? = nil, task: String? = nil) -> LeoChatMessage {
        LeoChatMessage(
            id: id, agent: "zeus", direction: .outbound, kind: .text, text: text ?? id, task: task,
            ts: base.addingTimeInterval(offset))
    }

    static func ids(_ timeline: LeoChatTimeline) -> [String] { timeline.messages.map(\.id) }

    @Test func outOfOrderMessagesKeepTimeOrderWithTiesBrokenByID() {
        var timeline = LeoChatTimeline()
        timeline.merge([Self.message("c", at: 20), Self.message("b", at: 10), Self.message("a", at: 10)])
        timeline.merge([Self.message("0", at: 0), Self.message("d", at: 30), Self.message("bb", at: 10)])
        #expect(Self.ids(timeline) == ["0", "a", "b", "bb", "c", "d"])
    }

    @Test func aRetimedMessageMovesWithoutDuplicating() {
        var timeline = LeoChatTimeline()
        timeline.merge([Self.message("a", at: 0), Self.message("b", at: 10), Self.message("c", at: 20)])
        timeline.merge([Self.message("c", at: 5)])
        #expect(Self.ids(timeline) == ["a", "c", "b"])
        timeline.merge([Self.message("a", at: 40)])
        #expect(Self.ids(timeline) == ["c", "b", "a"])
        #expect(timeline.message(id: "a")?.ts == Self.base.addingTimeInterval(40))
        #expect(timeline.message(id: "c")?.ts == Self.base.addingTimeInterval(5))
    }

    @Test func anEditAtTheSameTimeReplacesInPlace() {
        var timeline = LeoChatTimeline()
        timeline.merge([Self.message("a", at: 0), Self.message("b", at: 10), Self.message("c", at: 10)])
        timeline.merge([Self.message("b", at: 10, text: "edited")])
        #expect(Self.ids(timeline) == ["a", "b", "c"])
        #expect(timeline.message(id: "b")?.text == "edited")
    }

    @Test func messageLookupMissesUnknownIDs() {
        var timeline = LeoChatTimeline()
        timeline.merge([Self.message("a", at: 0)])
        #expect(timeline.message(id: "zzz") == nil)
    }

    @Test func aLiveCopyMergedDuringAFetchBeatsThePagesOlderCopy() {
        var timeline = LeoChatTimeline()
        timeline.beginFetch()
        timeline.mergeLive(Self.message("b", at: 10, text: "live"), isFetching: true)
        timeline.mergePage(LeoChatPage(messages: [Self.message("a", at: 0), Self.message("b", at: 10, text: "old")], hasMore: false))
        #expect(Self.ids(timeline) == ["a", "b"])
        #expect(timeline.message(id: "b")?.text == "live")
    }

    @Test func aLiveCopyDoesNotOutrankAPageAfterTheFetchEnds() {
        var timeline = LeoChatTimeline()
        timeline.beginFetch()
        timeline.mergeLive(Self.message("b", at: 10, text: "live"), isFetching: true)
        timeline.endFetch()
        timeline.mergePage(LeoChatPage(messages: [Self.message("b", at: 10, text: "page")], hasMore: false))
        #expect(timeline.message(id: "b")?.text == "page")
    }

    @Test func beginFetchClearsTheGuard() {
        var timeline = LeoChatTimeline()
        timeline.mergeLive(Self.message("b", at: 10, text: "live"), isFetching: true)
        timeline.beginFetch()
        timeline.mergePage(LeoChatPage(messages: [Self.message("b", at: 10, text: "page")], hasMore: false))
        #expect(timeline.message(id: "b")?.text == "page")
    }

    @Test func aLiveMessageNotDuringAFetchIsNotGuarded() {
        var timeline = LeoChatTimeline()
        timeline.mergeLive(Self.message("b", at: 10, text: "live"), isFetching: false)
        timeline.mergePage(LeoChatPage(messages: [Self.message("b", at: 10, text: "page")], hasMore: false))
        #expect(timeline.message(id: "b")?.text == "page")
    }

    @Test func knownTasksAccumulateAcrossMerges() {
        var timeline = LeoChatTimeline(knownTasks: ["old"])
        timeline.merge([Self.message("a", at: 0, task: "digest")])
        timeline.merge([Self.message("b", at: 1, task: "backup"), Self.message("c", at: 2)])
        #expect(timeline.knownTasks == ["old", "digest", "backup"])
    }

    @Test func aDuplicateIDWithinOnePageKeepsTheLaterCopy() {
        var timeline = LeoChatTimeline()
        timeline.mergePage(
            LeoChatPage(messages: [Self.message("a", at: 0, text: "first"), Self.message("a", at: 0, text: "second")], hasMore: true))
        #expect(Self.ids(timeline) == ["a"])
        #expect(timeline.message(id: "a")?.text == "second")
    }

    @Test func aDuplicateIDWithinOnePageKeepsTheLaterCopyEvenWhenRetimed() {
        var timeline = LeoChatTimeline()
        timeline.merge([Self.message("a", at: 0), Self.message("b", at: 10)])
        timeline.merge([Self.message("a", at: 5, text: "first"), Self.message("a", at: 20, text: "second")])
        #expect(Self.ids(timeline) == ["b", "a"])
        #expect(timeline.message(id: "a")?.text == "second")
    }

    @Test func hasMoreFollowsTheLatestPage() {
        var timeline = LeoChatTimeline()
        timeline.mergePage(LeoChatPage(messages: [Self.message("a", at: 0)], hasMore: true))
        #expect(timeline.hasMore)
        timeline.mergePage(LeoChatPage(messages: [], hasMore: false))
        #expect(!timeline.hasMore)
    }

    @Test func newestAndOldestFollowTimeOrder() {
        var timeline = LeoChatTimeline()
        timeline.merge([Self.message("b", at: 10), Self.message("a", at: 0)])
        #expect(timeline.oldest?.id == "a")
        #expect(timeline.newest?.id == "b")
    }

    @Test func aLargePageMergesWithRetimesAndDuplicatesLikeASmallOne() {
        var timeline = LeoChatTimeline()
        timeline.merge([Self.message("a", at: 0), Self.message("b", at: 10)])
        var page = (0..<40).map { Self.message(String(format: "p%02d", $0), at: TimeInterval(100 - $0)) }
        page.append(Self.message("a", at: 500, text: "moved"))
        page.append(Self.message("p00", at: 1, text: "later copy"))
        timeline.merge(page)
        #expect(timeline.messages.count == 42)
        #expect(zip(timeline.messages, timeline.messages.dropFirst()).allSatisfy { ($0.ts, $0.id) < ($1.ts, $1.id) })
        #expect(timeline.newest?.id == "a")
        #expect(timeline.message(id: "a")?.text == "moved")
        #expect(timeline.message(id: "p00")?.text == "later copy")
        timeline.merge([Self.message("p00", at: 2000)])
        #expect(timeline.newest?.id == "p00")
        #expect(timeline.messages.count == 42)
    }
}
