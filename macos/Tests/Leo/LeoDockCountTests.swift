import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// B-494: the Dock badge must only count agents a user can still act on.
/// A stopped agent has no live attachment to focus (the only thing that
/// acknowledges the count), and the inbox already drops it (D-1052), so
/// counting it left a badge that nothing could clear.
@MainActor @Suite(.timeLimit(.minutes(1)))
struct LeoDockCountTests {
    private func row(_ name: String, status: LeoAgentStatus) -> LeoAgentRow {
        LeoAgentRow(host: .local, name: name, template: nil, status: status, activity: .idle, actionDetail: nil)
    }

    private func reducer(finished names: [String]) -> LeoAttentionReducer {
        var reducer = LeoAttentionReducer()
        reducer.switchHost(.local)
        reducer.applyBaseline(names.reduce(into: [:]) { $0[$1] = LeoAttentionSignal(state: .finished, revision: 1) })
        return reducer
    }

    @Test func aStoppedAgentsLeftoverAttentionNeverCountsOnTheDock() {
        let snapshot = LeoSidebarSnapshot(rows: [row("alpha", status: .stopped)], connectivity: .connected, generation: 1)

        #expect(snapshot.overlayingAttention(reducer(finished: ["alpha"])).attentionCount == 0)
    }

    @Test func aRunningAgentStillCountsBesideAStoppedOne() {
        let snapshot = LeoSidebarSnapshot(
            rows: [row("alpha", status: .stopped), row("beta", status: .running)], connectivity: .connected, generation: 1
        )

        #expect(snapshot.overlayingAttention(reducer(finished: ["alpha", "beta"])).attentionCount == 1)
    }
}
