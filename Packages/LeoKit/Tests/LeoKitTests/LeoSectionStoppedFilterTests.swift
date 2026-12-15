import Testing

@testable import LeoKit

struct LeoSectionStoppedFilterTests {
    private static let members = ["a", "b", "c", "d"]
    private static let stopped: Set<String> = ["b", "d"]

    private static func split(members: [String] = members, stopped: Set<String> = stopped, keep: Set<String> = []) -> (shown: [String], hiddenCount: Int) {
        LeoSectionStoppedFilter.split(members: members, isStopped: { stopped.contains($0) }, keep: keep)
    }

    @Test func hidesStoppedMembersAndCountsThem() {
        let result = Self.split()
        #expect(result.shown == ["a", "c"])
        #expect(result.hiddenCount == 2)
    }

    @Test func aKeptStoppedMemberStaysShownInPlace() {
        let result = Self.split(keep: ["b"])
        #expect(result.shown == ["a", "b", "c"])
        #expect(result.hiddenCount == 1)
    }

    @Test func revealingEveryStoppedMemberHidesNone() {
        let result = Self.split(keep: ["b", "d"])
        #expect(result.shown == Self.members)
        #expect(result.hiddenCount == 0)
    }

    @Test func aSectionOfOnlyStoppedMembersShowsNothing() {
        let result = Self.split(stopped: Set(Self.members))
        #expect(result.shown.isEmpty)
        #expect(result.hiddenCount == 4)
    }

    @Test func noStoppedMembersChangesNothing() {
        let result = Self.split(stopped: [])
        #expect(result.shown == Self.members)
        #expect(result.hiddenCount == 0)
    }

    @Test func keepingAnAgentOutsideTheSectionChangesNothing() {
        #expect(Self.split(keep: ["elsewhere"]).hiddenCount == 2)
    }

    @Test func memberOrderIsPreserved() {
        #expect(Self.split(members: ["d", "c", "b", "a"], keep: ["b"]).shown == ["c", "b", "a"])
    }
}
