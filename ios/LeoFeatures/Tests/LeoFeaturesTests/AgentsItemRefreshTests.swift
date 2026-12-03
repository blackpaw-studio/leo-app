import Foundation
import LeoKit
import Testing

@testable import LeoFeatures

/// Which Agents list items are redrawn in place and which are rebuilt, when
/// one snapshot changes both.
struct AgentsItemRefreshTests {
    private let zeus = AgentRef(daemonID: "d", name: "zeus")
    private let hera = AgentRef(daemonID: "d", name: "hera")
    private let ares = AgentRef(daemonID: "d", name: "ares")

    private func agent(_ name: String, activity: LeoActivity = .idle) -> Agent {
        Agent(name: name, status: .running, activity: activity)
    }

    private func plan(
        previous: [AgentRef: Agent], current: [AgentRef: Agent], previousTiles: Set<AgentRef> = [], tiles: Set<AgentRef> = [],
        rowTilesChanged: Bool = false, running: Set<AgentRef> = [], alsoReloaded: Set<AgentRef> = []
    ) -> AgentsItemRefresh.Plan {
        func kinds(_ agents: [AgentRef: Agent], _ tiles: Set<AgentRef>) -> [AgentRef: AgentsCellKind] {
            Dictionary(uniqueKeysWithValues: agents.keys.map { ($0, tiles.contains($0) ? .tile : .row) })
        }
        return AgentsItemRefresh.plan(
            previous: previous, current: current, previousKinds: kinds(previous, previousTiles), currentKinds: kinds(current, tiles),
            rowTilesChanged: rowTilesChanged, runningTasks: running, alsoReloaded: alsoReloaded
        )
    }

    @Test func anItemThatCrossedBetweenRowAndTileIsReloadedNeverReconfigured() {
        // The last emoji rows agent moves into a tiles section: the rows'
        // image width changes for everyone (rowTilesChanged) and the moved item
        // needs the other cell kind, which a reconfigure cannot give it.
        let agents = [zeus: agent("zeus"), hera: agent("hera")]
        let result = plan(previous: agents, current: agents, previousTiles: [hera], tiles: [hera, zeus], rowTilesChanged: true)
        #expect(result.reload == [zeus])
        #expect(result.reconfigure == [hera])
    }

    @Test func anItemWhoseCellKindChangedBetweenStylesIsReloaded() {
        let agents = [zeus: agent("zeus")]
        let result = AgentsItemRefresh.plan(
            previous: agents, current: agents, previousKinds: [zeus: .tile], currentKinds: [zeus: .chip],
            rowTilesChanged: false, runningTasks: [], alsoReloaded: []
        )
        #expect(result.reload == [zeus])
    }

    @Test func aChangedAgentIsReconfiguredInPlace() {
        let previous = [zeus: agent("zeus"), hera: agent("hera")]
        let current = [zeus: agent("zeus", activity: .working), hera: agent("hera")]
        let result = plan(previous: previous, current: current)
        #expect(result.reload.isEmpty)
        #expect(result.reconfigure == [zeus])
    }

    @Test func aRunningTaskIsRedrawnOnTheTick() {
        let agents = [zeus: agent("zeus"), hera: agent("hera")]
        #expect(plan(previous: agents, current: agents, running: [hera]).reconfigure == [hera])
    }

    @Test func aNewAgentIsNotACrossing() {
        let previous = [zeus: agent("zeus")]
        let current = [zeus: agent("zeus"), ares: agent("ares")]
        let result = plan(previous: previous, current: current, tiles: [ares])
        #expect(result.reload.isEmpty)
    }

    @Test func itemsOfAReloadedSectionAreNotReconfiguredToo() {
        let agents = [zeus: agent("zeus"), hera: agent("hera")]
        let result = plan(previous: agents, current: agents, rowTilesChanged: true, alsoReloaded: [zeus])
        #expect(result.reconfigure == [hera])
    }
}
