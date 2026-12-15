import Foundation
import LeoKit
import Testing

@testable import LeoFeatures

/// How the Agents blocks map to collection-view sections and cell kinds.
struct AgentsLayoutPlanTests {
    private let header = AgentsListSection.Header(
        daemon: .dionysus, connection: .connected, showsDaemon: false, heading: .section("S")
    )

    private func block(_ style: LeoSectionStyle, _ names: [String], focus: String? = nil) -> AgentsListSection {
        let agents = names.map { Agent(name: $0, status: .running) }
        return AgentsListSection(
            id: .init(daemonID: "d", key: "section:s"), header: header, style: style, agents: agents,
            focus: focus.flatMap { name in agents.first { $0.name == name } },
            helpers: agents.filter { $0.name != focus }
        )
    }

    private func plan(_ style: LeoSectionStyle, _ names: [String] = ["a", "b"], focus: String? = nil) -> [AgentsLayoutPlan.Section] {
        AgentsLayoutPlan.sections(for: [block(style, names, focus: focus)])
    }

    @Test func eachStyleMapsToItsLayoutKind() {
        #expect(plan(.rows).map(\.kind) == [.list])
        #expect(plan(.compact).map(\.kind) == [.list])
        #expect(plan(.tiles).map(\.kind) == [.tiles])
        #expect(plan(.chips).map(\.kind) == [.chips])
        #expect(plan(.unknown("future")).map(\.kind) == [.list])
    }

    @Test func eachStyleUsesItsCellKind() {
        #expect(plan(.rows)[0].cell == .row)
        #expect(plan(.compact)[0].cell == .compactRow)
        #expect(plan(.tiles)[0].cell == .tile)
        #expect(plan(.chips)[0].cell == .chip)
    }

    @Test func focusSplitsIntoAHeroThenAHelpersSection() {
        let result = plan(.focus, ["a", "b", "c"], focus: "a")
        #expect(result.map(\.kind) == [.focusHero, .focusHelpers])
        #expect(result[0].refs.map(\.name) == ["a"])
        #expect(result[1].refs.map(\.name) == ["b", "c"])
        #expect(result[0].showsHeader)
        #expect(!result[1].showsHeader)
        #expect(result[1].id != result[0].id)
        #expect(result[1].id.part == .helpers)
    }

    @Test func aFocusSectionWithNoHelpersHasOnlyTheHero() {
        #expect(plan(.focus, ["a"], focus: "a").map(\.kind) == [.focusHero])
    }

    @Test func aFocusSectionWithNoFocusShowsNothingButItsHeaderHero() {
        #expect(plan(.focus, [], focus: nil).map(\.kind) == [.focusHero])
        #expect(plan(.focus, [], focus: nil)[0].refs.isEmpty)
    }

    @Test func everyItemIsInExactlyOneSection() {
        let refs = plan(.focus, ["a", "b", "c"], focus: "b").flatMap(\.refs)
        #expect(Set(refs).count == 3 && refs.count == 3)
    }

    private func reloads(from old: LeoSectionStyle, to new: LeoSectionStyle) -> [AgentsListSection.ID] {
        let before = AgentsLayoutPlan.sections(for: [block(old, ["a", "b", "c"], focus: "a")])
        let after = AgentsLayoutPlan.sections(for: [block(new, ["a", "b", "c"], focus: "a")])
        let id = AgentsListSection.ID(daemonID: "d", key: "section:s")
        return AgentsLayoutPlan.sectionReloads(previous: before, current: after, restyled: [id])
    }

    @Test func restyleNeverReloadsASectionAbsentFromThePreviousLayout() {
        let styles: [LeoSectionStyle] = [.rows, .chips, .focus]
        for old in styles {
            for new in styles where old != new {
                let previousIDs = Set(AgentsLayoutPlan.sections(for: [block(old, ["a", "b", "c"], focus: "a")]).map(\.id))
                let result = reloads(from: old, to: new)
                #expect(Set(result).isSubset(of: previousIDs), "\(old) -> \(new)")
                #expect(result.count == Set(result).count)
            }
        }
    }

    @Test func restyleToFocusReloadsTheSectionThatExistedBefore() {
        #expect(reloads(from: .chips, to: .focus) == [.init(daemonID: "d", key: "section:s")])
    }

    @Test func restyleOutOfFocusReloadsBothSectionsOnlyWhenBothSurvive() {
        // focus -> chips: the helpers section disappears, so only the block's own ID is reloaded.
        #expect(reloads(from: .focus, to: .chips) == [.init(daemonID: "d", key: "section:s")])
    }
}
