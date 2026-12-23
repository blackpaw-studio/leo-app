import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// What VoiceOver says for a chip, tile, focus card and compact row: one
/// element, the display name as its label, and the state, unread count,
/// progress and detail line as its value.
struct LeoAgentAccessibilityTests {
    private static let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    private func row(attention: LeoAttentionBadge? = nil, tasks: [LeoAgentTask] = [], lastTurn: LeoTurnPreview? = nil) -> LeoAgentRow {
        LeoAgentRow(
            host: .local, name: "alpha", template: "claude", status: .running, activity: .idle, actionDetail: nil,
            attention: attention, lastTurn: lastTurn, tasks: LeoRowTasks(tasks: tasks, etaAt: [:])
        )
    }

    private var buildTask: LeoAgentTask {
        LeoAgentTask(
            id: "b", title: "Build Leo", mode: .determinate, percent: 62, status: "Compiling", state: .running, stale: false,
            startedAt: Self.t0, updatedAt: Self.t0.addingTimeInterval(10), endedAt: nil
        )
    }

    @Test func theLabelIsTheNameAndTheCardAddsFocusAgent() {
        #expect(LeoAgentAccessibility.label(name: "Alpha") == "Alpha")
        #expect(LeoAgentAccessibility.label(name: "Alpha", isFocus: true) == "Alpha, focus agent")
    }

    @Test func theValueCarriesStateUnreadProgressAndDetailInOrder() {
        let value = LeoAgentAccessibility.value(row: row(tasks: [buildTask]), error: nil, unreadCount: 3, now: Self.t0.addingTimeInterval(20))
        let parts = value.components(separatedBy: ", ")
        #expect(parts.first == "Idle")
        #expect(value.contains("3 unread"))
        #expect(value.contains("62 percent"))
        let state = value.range(of: "Idle")!.lowerBound
        let unread = value.range(of: "3 unread")!.lowerBound
        let progress = value.range(of: "62 percent")!.lowerBound
        #expect(state < unread && unread < progress)
    }

    @Test func theValueSaysHowManyDispatchesThereAre() {
        let running = LeoDispatchCount([LeoDispatch(id: "d1", status: "running"), LeoDispatch(id: "d2", status: "running")])
        let without = LeoAgentAccessibility.value(row: row(), error: nil, unreadCount: 0)
        let with = LeoAgentAccessibility.value(row: row(), error: nil, unreadCount: 0, dispatches: running)
        #expect(with == without + ", 2 dispatches running")
        #expect(LeoAgentAccessibility.value(row: row(), error: nil, unreadCount: 0, dispatches: LeoDispatchCount([])) == without)
    }

    @Test func noUnreadMeansNoUnreadPhrase() {
        #expect(!LeoAgentAccessibility.value(row: row(), error: nil, unreadCount: 0).contains("unread"))
    }

    @Test func theDetailLineIsSpokenWhenThereIsNoProgress() {
        let turn = LeoTurnPreview(text: "Fixed the bug", outcome: .completed)
        let value = LeoAgentAccessibility.value(row: row(lastTurn: turn), error: nil, unreadCount: 0)
        #expect(value.contains(LeoAgentRowPresentation(row: row(lastTurn: turn), error: nil).detail.text))
    }

    @Test func theStateIsSpoken() {
        #expect(LeoAgentAccessibility.value(row: row(attention: .needsInput), error: nil, unreadCount: 0).hasPrefix("Needs you"))
    }

    @Test func aCompactRowsTooltipCarriesTheDetailLineAndTheProgress() {
        let busy = LeoAgentRowPresentation(row: row(tasks: [buildTask]), error: nil, now: Self.t0.addingTimeInterval(20))
        #expect(busy.compactHelp.contains(busy.detail.text))
        #expect(busy.compactHelp.contains("62%"))
        let turn = LeoTurnPreview(text: "Fixed the bug", outcome: .completed)
        let quiet = LeoAgentRowPresentation(row: row(lastTurn: turn), error: nil)
        #expect(quiet.compactHelp.contains(quiet.detail.text))
    }
}
