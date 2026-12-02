import Foundation
import Testing

@testable import LeoKit

struct LeoSectionLayoutModelTests {
    static let contractJSON = """
    {"ok":true,"data":{"rev":7,"sections":[
      {"id":"5C1E0000-0000-4000-8000-000000000001","name":"Assistants","density":"tiles","agents":["home","health","trader"]},
      {"id":"9A0B0000-0000-4000-8000-000000000002","name":"Pinned","density":"rows","agents":["leo-app"]}]}}
    """

    @Test func decodesTheContractEnvelopeVerbatim() throws {
        let layout = try LeoDaemonEnvelope<LeoSectionLayout>.decode(Data(Self.contractJSON.utf8)).value()

        #expect(layout.rev == 7)
        #expect(layout.sections.map(\.name) == ["Assistants", "Pinned"])
        #expect(layout.sections.map(\.density) == [.tiles, .rows])
        #expect(layout.sections[0].agents == ["home", "health", "trader"])
        #expect(layout.sections[1].id == "9A0B0000-0000-4000-8000-000000000002")
    }

    @Test func decodesTheNeverStoredLayout() throws {
        let layout = try LeoDaemonEnvelope<LeoSectionLayout>.decode(Data(#"{"ok":true,"data":{"rev":0,"sections":[]}}"#.utf8)).value()
        #expect(layout == .empty)
    }

    @Test func putBodyCarriesBaseRevAndSections() throws {
        let layout = try LeoDaemonEnvelope<LeoSectionLayout>.decode(Data(Self.contractJSON.utf8)).value()
        let body = try JSONEncoder().encode(LeoSectionLayoutPutBody(baseRev: layout.rev, sections: layout.sections))
        let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])

        #expect(Set(object.keys) == ["base_rev", "sections"])
        #expect(object["base_rev"] as? Int == 7)
        let first = try #require((object["sections"] as? [[String: Any]])?.first)
        #expect(Set(first.keys) == ["id", "name", "density", "sort", "agents"])
        #expect(first["sort"] as? String == "manual")
        #expect(first["density"] as? String == "tiles")
        let decoded = try JSONDecoder().decode(LeoSectionLayoutPutBody.self, from: body)
        #expect(decoded.baseRev == 7 && decoded.sections == layout.sections)
    }

    @Test func findsTheSectionContainingAnAgent() {
        let layout = LeoSectionLayout(rev: 1, sections: [
            LeoAgentSection(id: "a", name: "A", density: .rows, agents: ["x"]),
            LeoAgentSection(id: "b", name: "B", density: .tiles, agents: ["y", "z"]),
        ])
        #expect(layout.section(containing: "z")?.id == "b")
        #expect(layout.section(containing: "nope") == nil)
    }
}

struct LeoSectionLayoutAdoptionTests {
    private static func layout(rev: Int, _ name: String) -> LeoSectionLayout {
        LeoSectionLayout(rev: rev, sections: [LeoAgentSection(id: LeoSectionOperationTests.idA, name: name, density: .rows)])
    }

    @Test func aHigherRevisionIsAdopted() {
        #expect(Self.layout(rev: 3, "held").adopting(Self.layout(rev: 4, "new")) == Self.layout(rev: 4, "new"))
    }

    @Test(arguments: [3, 2, 0])
    func anEqualOrLowerRevisionIsDropped(rev: Int) {
        let held = Self.layout(rev: 3, "held")
        #expect(held.adopting(Self.layout(rev: rev, "stale")) == held)
    }

    @Test func anyStoredLayoutBeatsTheEmptyOneHeldBeforeTheFirstFetch() {
        #expect(LeoSectionLayout.empty.adopting(Self.layout(rev: 1, "first")) == Self.layout(rev: 1, "first"))
    }
}
