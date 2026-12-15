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

    // MARK: field presence at an equal rev
    //
    // The daemon bumps `rev` only when it stores something, so a leo upgrade or
    // rollback answers the same `rev` with a field now present or now absent.

    private static let idA = "5C1E0000-0000-4000-8000-00000000000A"
    private static let idB = "5C1E0000-0000-4000-8000-00000000000B"

    private static func held(styleRaw: String?, hideStopped: Bool?, name: String = "held") -> LeoSectionLayout {
        LeoSectionLayout(rev: 3, sections: [
            LeoAgentSection(id: idA, name: name, density: .rows, styleRaw: styleRaw, hideStopped: hideStopped, agents: ["a"]),
            LeoAgentSection(id: idB, name: "B", density: .rows, styleRaw: styleRaw, hideStopped: hideStopped, agents: ["b"]),
        ])
    }

    @Test func anUpgradeAtTheSameRevTakesTheNewlyPresentFields() {
        let upgraded = Self.held(styleRaw: "", hideStopped: false, name: "stale")
            .adopting(Self.held(styleRaw: "focus", hideStopped: true))
        // Held content stays; only presence is reconciled, with the incoming value.
        #expect(Self.held(styleRaw: nil, hideStopped: nil).adopting(Self.held(styleRaw: "", hideStopped: false)).sections.map(\.supportsStyle) == [true, true])
        let adopted = Self.held(styleRaw: nil, hideStopped: nil).adopting(Self.held(styleRaw: "compact", hideStopped: true, name: "incoming"))
        #expect(adopted.sections.map(\.name) == ["held", "B"])
        #expect(adopted.sections.map(\.styleRaw) == ["compact", "compact"])
        #expect(adopted.sections.map(\.hideStopped) == [true, true])
        #expect(upgraded.sections.map(\.hideStopped) == [false, false], "present on both sides keeps the held value")
    }

    @Test func aRollbackAtTheSameRevClearsTheFields() {
        let adopted = Self.held(styleRaw: "focus", hideStopped: true).adopting(Self.held(styleRaw: nil, hideStopped: nil))
        #expect(adopted.sections.map(\.styleRaw) == [nil, nil])
        #expect(adopted.sections.map(\.hideStopped) == [nil, nil])
        #expect(!adopted.sections[0].supportsStyle && !adopted.sections[0].supportsHideStopped)
    }

    @Test func aRollbackedDaemonNeverReceivesTheFieldsOnTheNextEdit() throws {
        let adopted = Self.held(styleRaw: "", hideStopped: false).adopting(Self.held(styleRaw: nil, hideStopped: nil))
        let edited = try adopted.applying(.rename(id: Self.idA, name: "Renamed"))
        let body = try JSONEncoder().encode(LeoSectionLayoutPutBody(baseRev: edited.rev, sections: edited.sections))
        let text = try #require(String(bytes: body, encoding: .utf8))
        #expect(!text.contains("hide_stopped") && !text.contains("\"style\""))
    }

    @Test func anEqualRevKeepsHeldValuesWhenBothSidesHaveTheField() {
        let adopted = Self.held(styleRaw: "focus", hideStopped: true).adopting(Self.held(styleRaw: "chips", hideStopped: false))
        #expect(adopted.sections.map(\.styleRaw) == ["focus", "focus"])
        #expect(adopted.sections.map(\.hideStopped) == [true, true])
    }

    @Test func presenceIsReconciledPerFieldAndPerSectionByID() {
        let held = LeoSectionLayout(rev: 3, sections: [
            LeoAgentSection(id: Self.idA, name: "A", density: .rows, styleRaw: "", agents: []),
            LeoAgentSection(id: Self.idB, name: "B", density: .rows, hideStopped: true, agents: []),
        ])
        // Reordered, B lost hide_stopped and gained style; A gained hide_stopped.
        let incoming = LeoSectionLayout(rev: 3, sections: [
            LeoAgentSection(id: Self.idB, name: "B", density: .rows, styleRaw: "tiles", agents: []),
            LeoAgentSection(id: Self.idA, name: "A", density: .rows, styleRaw: "", hideStopped: true, agents: []),
            LeoAgentSection(id: "5C1E0000-0000-4000-8000-0000000000FF", name: "New", density: .rows, agents: []),
        ])
        let adopted = held.adopting(incoming)
        #expect(adopted.sections.map(\.id) == [Self.idA, Self.idB], "held sections and order stay")
        #expect(adopted.sections.map(\.styleRaw) == ["", "tiles"])
        #expect(adopted.sections.map(\.hideStopped) == [true, nil])
    }

    @Test(arguments: [2, 0])
    func aLowerRevIsStillDroppedWholesale(rev: Int) {
        let held = Self.held(styleRaw: "focus", hideStopped: true)
        let stale = LeoSectionLayout(rev: rev, sections: Self.held(styleRaw: nil, hideStopped: nil).sections)
        #expect(held.adopting(stale) == held)
    }

    @Test func anyStoredLayoutBeatsTheEmptyOneHeldBeforeTheFirstFetch() {
        #expect(LeoSectionLayout.empty.adopting(Self.layout(rev: 1, "first")) == Self.layout(rev: 1, "first"))
    }
}
