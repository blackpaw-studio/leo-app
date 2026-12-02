import Foundation
import Testing

@testable import LeoKit

struct LeoSectionMigrationTests {
    private static let fixedID = "5C1E0000-0000-4000-8000-0000000000FF"

    private static func plan(server: LeoSectionLayout, pins: [String]) -> LeoSectionMigration.Plan {
        LeoSectionMigration.plan(server: server, localPins: pins, makeID: { fixedID })
    }

    @Test func aDaemonWithNoLayoutAndLocalPinsGetsAPinnedRowsSection() {
        let plan = Self.plan(server: .empty, pins: ["b", "a"])

        let expected = LeoSectionLayout(rev: 0, sections: [
            LeoAgentSection(id: Self.fixedID, name: "Pinned", density: .rows, agents: ["b", "a"]),
        ])
        #expect(plan == .put(expected))
    }

    @Test func pinsAreDedupedAndBlankNamesDropped() {
        let plan = Self.plan(server: .empty, pins: ["a", "", "a", "b"])
        guard case .put(let layout) = plan else {
            Issue.record("expected a put, got \(plan)")
            return
        }
        #expect(layout.sections[0].agents == ["a", "b"])
    }

    @Test func aDaemonThatAlreadyHasALayoutClearsLocalPinsWithoutMerging() {
        let server = LeoSectionLayout(rev: 2, sections: [])
        #expect(Self.plan(server: server, pins: ["a"]) == .clearLocalOnly)
    }

    @Test(arguments: [0, 5])
    func noLocalPinsMeansNothingToDo(rev: Int) {
        #expect(Self.plan(server: LeoSectionLayout(rev: rev, sections: []), pins: []) == .nothing)
        #expect(Self.plan(server: LeoSectionLayout(rev: rev, sections: []), pins: [""]) == .nothing)
    }

    // MARK: Assistants suggestion

    private static let layout = LeoSectionLayout(rev: 1, sections: [
        LeoAgentSection(id: LeoSectionOperationTests.idA, name: "A", density: .rows, agents: ["placed"]),
    ])

    @Test func suggestsRepoLessAgentsInNoSectionOnceThereAreEnough() {
        let agents = [
            LeoAgent(name: "home"), LeoAgent(name: "placed"), LeoAgent(name: "health"), LeoAgent(name: "trader"),
        ]
        #expect(LeoSectionMigration.assistantSuggestion(agents: agents, layout: Self.layout) == ["home", "health", "trader"])
    }

    @Test func repoBoundAgentsAreNeverSuggested() {
        let agents = [LeoAgent(name: "home"), LeoAgent(name: "health"), LeoAgent(name: "code", repo: "blackpaw/app"), LeoAgent(name: "trader")]
        #expect(LeoSectionMigration.assistantSuggestion(agents: agents, layout: .empty) == ["home", "health", "trader"])
    }

    @Test func fewerThanTheMinimumSuggestsNothing() {
        let agents = [LeoAgent(name: "home"), LeoAgent(name: "health")]
        #expect(LeoSectionMigration.assistantSuggestion(agents: agents, layout: .empty) == nil)
        #expect(LeoSectionMigration.assistantSuggestion(agents: agents, layout: .empty, minimum: 2) == ["home", "health"])
    }
}
