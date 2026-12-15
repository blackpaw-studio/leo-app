import Foundation
import Testing

@testable import LeoKit

struct LeoSectionHideStoppedTests {
    private static let idA = LeoSectionOperationTests.idA
    private static let idB = LeoSectionOperationTests.idB
    private static let missing = "5C1E0000-0000-4000-8000-0000000000FF"

    private static func layout(hideStopped: Bool?) -> LeoSectionLayout {
        LeoSectionLayout(rev: 4, sections: [
            LeoAgentSection(id: idA, name: "A", density: .rows, styleRaw: "", sort: .activity, hideStopped: hideStopped, agents: ["a1", "a2", "a3"]),
            LeoAgentSection(id: idB, name: "B", density: .tiles, styleRaw: "", hideStopped: hideStopped, agents: ["b1"]),
        ])
    }

    private static func decodeSection(_ extra: String) throws -> LeoAgentSection {
        let json = #"{"id":"\#(idA)","name":"A","density":"rows","agents":["a1"]\#(extra)}"#
        return try JSONDecoder().decode(LeoAgentSection.self, from: Data(json.utf8))
    }

    // MARK: coding

    @Test(arguments: [true, false])
    func decodesThePresentField(value: Bool) throws {
        let section = try Self.decodeSection(#","hide_stopped":\#(value)"#)
        #expect(section.supportsHideStopped)
        #expect(section.hidesStopped == value)
    }

    @Test func anAbsentFieldReadsAsUnsupportedAndNotHiding() throws {
        let section = try Self.decodeSection("")
        #expect(!section.supportsHideStopped)
        #expect(!section.hidesStopped)
    }

    @Test(arguments: [true, false])
    func encodesTheFieldItWasSent(value: Bool) throws {
        let section = try Self.decodeSection(#","hide_stopped":\#(value)"#)
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(section)) as? [String: Any]
        #expect(object?["hide_stopped"] as? Bool == value)
    }

    @Test func anOldDaemonNeverReceivesTheField() throws {
        let section = try Self.decodeSection("")
        let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(section)) as? [String: Any]
        #expect(object?.keys.contains("hide_stopped") == false)
    }

    // MARK: setHideStopped

    @Test(arguments: [true, false])
    func setHideStoppedStoresTheFlag(value: Bool) throws {
        let changed = try Self.layout(hideStopped: !value).applying(.setHideStopped(id: Self.idA, value))
        #expect(changed.sections[0].hidesStopped == value)
        #expect(changed.sections[0].supportsHideStopped)
    }

    @Test func setHideStoppedLeavesOtherSectionsAlone() throws {
        let before = Self.layout(hideStopped: false)
        let changed = try before.applying(.setHideStopped(id: Self.idA, true))
        #expect(changed.sections[1] == before.sections[1])
        #expect(changed.sections[0].agents == before.sections[0].agents)
        #expect(changed.sections[0].sort == .activity)
    }

    @Test func setHideStoppedOnADaemonWithoutTheFieldThrows() {
        #expect(throws: LeoSectionError.hideStoppedUnsupported) {
            try Self.layout(hideStopped: nil).applying(.setHideStopped(id: Self.idA, true))
        }
    }

    @Test func setHideStoppedOnAMissingSectionThrows() {
        #expect(throws: LeoSectionError.sectionMissing(Self.missing)) {
            try Self.layout(hideStopped: false).applying(.setHideStopped(id: Self.missing, true))
        }
    }

    // MARK: every other edit keeps the flag

    @Test(arguments: [
        LeoSectionOperation.moveAgent("a1", toSection: idB, index: nil),
        .removeAgent("a1"),
        .rename(id: idA, name: "Renamed"),
        .setStyle(id: idA, .focus),
        .setSort(id: idA, .status),
        .makeFocus(id: idA, agent: "a3"),
        .reorderSorted(id: idA, agent: "a3", toIndex: 0, shown: ["a1", "a2", "a3"]),
        .moveSection(id: idB, toIndex: 0),
        .create(id: "5C1E0000-0000-4000-8000-0000000000FE", name: "N", density: .rows, agents: ["a1"], index: nil),
        .delete(id: idA),
    ])
    func otherOperationsKeepTheFlag(op: LeoSectionOperation) throws {
        let before = Self.layout(hideStopped: true)
        let changed = try before.applying(op)
        // A created section starts false; every pre-existing section that is left keeps true.
        let kept = changed.sections.filter { $0.id == Self.idA || $0.id == Self.idB }
        #expect(!kept.isEmpty && kept.allSatisfy { $0.hideStopped == true })
        #expect(changed.sections.allSatisfy { $0.supportsHideStopped })
    }

    @Test func aNewSectionInheritsFalseWhenTheDaemonSupportsTheField() throws {
        let created = try Self.layout(hideStopped: true).applying(.create(id: Self.missing, name: "N", density: .rows, agents: [], index: nil))
        #expect(created.sections.last?.hideStopped == false)
    }

    @Test func aNewSectionOnADaemonWithoutTheFieldHasNone() throws {
        let created = try Self.layout(hideStopped: nil).applying(.create(id: Self.missing, name: "N", density: .rows, agents: [], index: nil))
        #expect(created.sections.last?.hideStopped == nil)
    }

    // MARK: writer

    @Test(arguments: LeoSectionLayoutClientTests.Wire.allCases)
    func aConflictRetryReappliesTheOperation(wire: LeoSectionLayoutClientTests.Wire) async throws {
        func json(_ id: String, _ flag: String = "false") -> String {
            #"{"id":"\#(id)","name":"S","density":"rows","hide_stopped":\#(flag),"agents":[]}"#
        }
        let stored = LeoSectionLayout(rev: 7, sections: [LeoAgentSection(id: Self.idA, name: "S", density: .rows, hideStopped: false)])
        let (client, requests) = wire.client([
            LeoSectionLayoutClientTests.conflict(rev: 9, [json(Self.idA), json(Self.idB)]),
            LeoSectionLayoutClientTests.ok(rev: 10, [json(Self.idA, "true"), json(Self.idB)]),
        ])

        let result = try await LeoSectionLayoutWriter().apply(.setHideStopped(id: Self.idA, true), to: stored, via: client)

        #expect(result.rev == 10 && result.sections[0].hidesStopped)
        let sent = try await requests()
        #expect(sent.count == 2)
        let retry = try JSONDecoder().decode(LeoSectionLayoutPutBody.self, from: try #require(sent.last?.body))
        #expect(retry.baseRev == 9)
        #expect(retry.sections.map(\.hideStopped) == [true, false])
    }
}
