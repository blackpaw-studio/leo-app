import Foundation
import Testing

@testable import LeoKit

struct LeoAgentOrderingTests {
    private static let t0 = Date(timeIntervalSince1970: 1_000_000)

    private static func key(
        _ name: String, display: String? = nil, last: TimeInterval? = nil, streak: TimeInterval? = nil,
        status: LeoAgentSortStatus = .runningOrIdle, spawned: TimeInterval? = nil
    ) -> LeoAgentSortKey {
        LeoAgentSortKey(
            name: name, displayName: display ?? name, lastActivity: last.map { t0.addingTimeInterval($0) },
            activeSince: streak.map { t0.addingTimeInterval($0) }, status: status, spawnedAt: spawned.map { t0.addingTimeInterval($0) }
        )
    }

    private static func order(_ keys: [LeoAgentSortKey], _ sort: LeoSectionSort) -> [String] {
        LeoAgentOrdering.ordered(keys, by: sort)
    }

    // MARK: manual

    @Test func manualAndUnknownKeepTheInputOrder() {
        let keys = [Self.key("c"), Self.key("a"), Self.key("b")]
        #expect(Self.order(keys, .manual) == ["c", "a", "b"])
        #expect(Self.order(keys, .unknown("future")) == ["c", "a", "b"])
    }

    // MARK: name

    @Test func nameSortsByDisplayNameIgnoringCase() {
        let keys = [Self.key("z1", display: "banana"), Self.key("z2", display: "Apple"), Self.key("z3", display: "cherry")]
        #expect(Self.order(keys, .name) == ["z2", "z1", "z3"])
    }

    @Test func nameTiesBreakByName() {
        let keys = [Self.key("b", display: "Same"), Self.key("a", display: "same")]
        #expect(Self.order(keys, .name) == ["a", "b"])
    }

    // MARK: activity

    @Test func activityIsNewestFirstWithMissingTimesLastByName() {
        let keys = [Self.key("old", last: 10), Self.key("none-b"), Self.key("new", last: 50), Self.key("none-a")]
        #expect(Self.order(keys, .activity) == ["new", "old", "none-a", "none-b"])
    }

    @Test func activityTiesBreakByDisplayName() {
        let keys = [Self.key("x", display: "Beta", last: 5), Self.key("y", display: "alpha", last: 5)]
        #expect(Self.order(keys, .activity) == ["y", "x"])
    }

    @Test func activeRowsLeadAndRankByStreakStart() {
        let keys = [
            Self.key("idle-new", last: 900),
            Self.key("busy-late", last: 100, streak: 80),
            Self.key("busy-early", last: 100, streak: 20),
        ]
        #expect(LeoAgentOrdering.activityOrdered(keys) == ["busy-late", "busy-early", "idle-new"])
    }

    @Test func aStreakHoldsItsPlaceWhenLastActivityTicks() {
        let before = [Self.key("a", last: 100, streak: 50), Self.key("b", last: 100, streak: 40)]
        let after = [Self.key("a", last: 101, streak: 50), Self.key("b", last: 102, streak: 40)]
        #expect(LeoAgentOrdering.activityOrdered(before) == LeoAgentOrdering.activityOrdered(after))
    }

    @Test func anActiveRowWithoutALastActivityStillRanksByItsStreak() {
        let keys = [Self.key("quiet", last: 500), Self.key("busy", streak: 10)]
        #expect(LeoAgentOrdering.activityOrdered(keys) == ["busy", "quiet"])
    }

    // MARK: status

    @Test func statusGoesNeedsYouWorkingRunningStopped() {
        let keys = [
            Self.key("s", status: .stopped), Self.key("r", status: .runningOrIdle),
            Self.key("w", status: .working), Self.key("n", status: .needsYou),
        ]
        #expect(Self.order(keys, .status) == ["n", "w", "r", "s"])
    }

    @Test func statusTiesBreakByDisplayName() {
        let keys = [Self.key("x", display: "Zed", status: .working), Self.key("y", display: "amy", status: .working)]
        #expect(Self.order(keys, .status) == ["y", "x"])
    }

    // MARK: created

    @Test func createdIsOldestFirstWithMissingLastByName() {
        let keys = [Self.key("new", spawned: 90), Self.key("none-b"), Self.key("old", spawned: 10), Self.key("none-a")]
        #expect(Self.order(keys, .created) == ["old", "new", "none-a", "none-b"])
    }

    @Test func createdTiesBreakByDisplayName() {
        let keys = [Self.key("x", display: "Beta", spawned: 5), Self.key("y", display: "alpha", spawned: 5)]
        #expect(Self.order(keys, .created) == ["y", "x"])
    }

    // MARK: generic

    @Test func ordersAnyElementsThroughTheirKeys() {
        struct Row: Equatable { let host: String; let key: LeoAgentSortKey }
        let rows = [Row(host: "h2", key: Self.key("same", last: 5)), Row(host: "h1", key: Self.key("same", last: 9))]
        let sorted = LeoAgentOrdering.activityOrdered(rows, key: \.key)
        #expect(sorted.map(\.host) == ["h1", "h2"])
    }
}
