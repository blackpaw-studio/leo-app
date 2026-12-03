import Foundation
import Testing

@testable import LeoKit

struct LeoSectionFocusTests {
    private static let t0 = Date(timeIntervalSince1970: 1_000_000)
    private static let stored = ["boss", "x", "y", "z"]

    private static func key(_ name: String, last: TimeInterval, working: Bool = false) -> LeoAgentSortKey {
        LeoAgentSortKey(
            name: name, displayName: name, lastActivity: t0.addingTimeInterval(last),
            activeSince: working ? t0.addingTimeInterval(last) : nil, status: working ? .working : .runningOrIdle
        )
    }

    @Test(arguments: LeoSectionSort.selectable)
    func theFocusIsTheFirstManualMemberUnderEverySort(sort: LeoSectionSort) {
        let keys = [Self.key("z", last: 50), Self.key("y", last: 40, working: true), Self.key("boss", last: 1), Self.key("x", last: 90)]
        let shown = LeoAgentOrdering.ordered(keys, by: sort)

        let split = LeoSectionFocus.split(stored: Self.stored, shown: shown)

        #expect(split.focus == "boss")
        #expect(Set(split.helpers) == ["x", "y", "z"])
        #expect(split.helpers == shown.filter { $0 != "boss" })
    }

    @Test func aMemberPulledIntoNeedsYouIsSkippedUntilItReturns() {
        #expect(LeoSectionFocus.split(stored: Self.stored, shown: ["z", "x", "y"]).focus == "x")
        #expect(LeoSectionFocus.split(stored: Self.stored, shown: ["z", "x", "y"]).helpers == ["z", "y"])
        #expect(LeoSectionFocus.split(stored: Self.stored, shown: ["z", "boss", "x", "y"]).focus == "boss")
    }

    @Test func storedNamesThatAreNotShownAreIgnored() {
        let split = LeoSectionFocus.split(stored: ["gone", "a"], shown: ["a", "b"])
        #expect(split.focus == "a")
        #expect(split.helpers == ["b"])
    }

    @Test func anEmptySectionHasNoFocus() {
        let split = LeoSectionFocus.split(stored: [], shown: [])
        #expect(split.focus == nil)
        #expect(split.helpers.isEmpty)
        #expect(LeoSectionFocus.split(stored: ["a"], shown: []).focus == nil)
    }

    @Test func shownMembersMissingFromTheStoredOrderAreAllHelpersWhenNoneMatch() {
        let split = LeoSectionFocus.split(stored: ["a"], shown: ["b", "c"])
        #expect(split.focus == nil)
        #expect(split.helpers == ["b", "c"])
    }

    /// Motion invariant: as agents work and the Activity order reshuffles
    /// frame to frame, the card never changes agent.
    @Test func theFocusAgentIsConstantAcrossActivitySnapshots() {
        var foci = Set<String?>()
        for frame in 0..<20 {
            let keys = Self.stored.enumerated().map { index, name in
                Self.key(name, last: Double((frame * (index + 3) * 7) % 97), working: (frame + index) % 3 == 0)
            }
            let shown = LeoAgentOrdering.ordered(keys, by: .activity)
            foci.insert(LeoSectionFocus.split(stored: Self.stored, shown: shown).focus)
        }
        #expect(foci == ["boss"])
    }
}
