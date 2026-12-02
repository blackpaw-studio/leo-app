import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A user section shown in its sort (spec 2026-12-02-section-sort): the
/// members are ordered by the section's mode while the stored `agents` order
/// (the Manual one) is left alone.
@MainActor struct LeoSidebarSectionSortTests {
    private static let id = "11111111-1111-1111-1111-111111111111"
    private static let base = Date(timeIntervalSince1970: 1_790_000_000)
    private let prefs = LeoSidebarPreferences()

    private func layout(_ sort: LeoSectionSort, _ agents: [String]) -> LeoSectionLayout {
        LeoSectionLayout(rev: 1, sections: [LeoAgentSection(id: Self.id, name: "Mine", density: .rows, sort: sort, agents: agents)])
    }

    private func members(_ rows: [LeoAgentRow], _ sort: LeoSectionSort, stored: [String]) -> [String] {
        let sections = LeoSidebarLayout.sections(rows: rows, query: "", preferences: prefs, host: .local, layout: layout(sort, stored))
        return sections.first { $0.id == "section:\(Self.id)" }?.rows.map(\.name) ?? []
    }

    private func row(
        _ name: String, displayName: String? = nil, status: LeoAgentStatus = .running, activity: LeoActivity = .idle,
        attention: LeoAttentionBadge? = nil, lastActive: TimeInterval? = nil, activeSince: TimeInterval? = nil, spawned: String? = nil
    ) -> LeoAgentRow {
        let metadata = lastActive.map {
            LeoAgentMetadata(lastActiveAt: Self.base.addingTimeInterval($0), isWorking: false, task: nil, activeSince: activeSince.map { Self.base.addingTimeInterval($0) })
        }
        return LeoAgentRow(
            host: .local, name: name, displayName: displayName, template: nil, status: status, activity: activity, actionDetail: nil,
            attention: attention, metadata: metadata, spawnedAt: spawned
        )
    }

    @Test func nameSortListsMembersAlphabeticallyWhileTheStoredOrderIsReversed() {
        let rows = [row("alpha"), row("bravo"), row("charlie")]
        #expect(members(rows, .name, stored: ["charlie", "bravo", "alpha"]) == ["alpha", "bravo", "charlie"])
        #expect(members(rows, .manual, stored: ["charlie", "bravo", "alpha"]) == ["charlie", "bravo", "alpha"])
    }

    @Test func nameSortReadsTheDisplayName() {
        let rows = [row("a-1", displayName: "Zed"), row("b-2", displayName: "Amy")]
        #expect(members(rows, .name, stored: ["a-1", "b-2"]) == ["b-2", "a-1"])
    }

    @Test func anUnknownSortShowsTheStoredOrder() {
        let rows = [row("alpha"), row("bravo")]
        #expect(members(rows, .unknown("rank"), stored: ["bravo", "alpha"]) == ["bravo", "alpha"])
    }

    @Test func activitySortPutsTheNewestFirstAndAgentsWithNoTimeLast() {
        let rows = [row("old", lastActive: 10), row("none"), row("new", lastActive: 500)]
        #expect(members(rows, .activity, stored: ["old", "none", "new"]) == ["new", "old", "none"])
    }

    @Test func statusSortGoesWorkingThenIdleThenStopped() {
        let rows = [row("off", status: .stopped), row("idle"), row("busy", activity: .working)]
        #expect(members(rows, .status, stored: ["off", "idle", "busy"]) == ["busy", "idle", "off"])
    }

    @Test func createdSortGoesOldestFirstAndAgentsWithNoValueLast() {
        let rows = [
            row("late", spawned: "2026-12-02T10:00:00Z"), row("none"), row("early", spawned: "2026-11-01T08:30:00.123Z"),
        ]
        #expect(members(rows, .created, stored: ["late", "none", "early"]) == ["early", "late", "none"])
    }

    @Test func aNeedsYouMemberStaysOutOfTheSortedSection() {
        let rows = [row("b"), row("a", attention: .needsInput), row("c")]
        #expect(members(rows, .name, stored: ["c", "b", "a"]) == ["b", "c"])
    }
}
