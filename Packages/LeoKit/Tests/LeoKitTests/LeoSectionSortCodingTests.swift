import Foundation
import Testing

@testable import LeoKit

struct LeoSectionSortCodingTests {
    private static let id = "5C1E0000-0000-4000-8000-000000000001"

    private static func decode(_ sortField: String) throws -> LeoAgentSection {
        let json = #"{"id":"\#(id)","name":"S","density":"rows","agents":["a"]\#(sortField)}"#
        return try JSONDecoder().decode(LeoAgentSection.self, from: Data(json.utf8))
    }

    private static func encodedObject(_ section: LeoAgentSection) throws -> [String: Any] {
        let data = try JSONEncoder().encode(section)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func aMissingSortReadsAsManual() throws {
        #expect(try Self.decode("").sort == .manual)
        #expect(try Self.decode(#","sort":null"#).sort == .manual)
    }

    @Test(arguments: [("manual", LeoSectionSort.manual), ("name", .name), ("activity", .activity), ("status", .status), ("created", .created)])
    func decodesEveryKnownMode(raw: String, expected: LeoSectionSort) throws {
        #expect(try Self.decode(#","sort":"\#(raw)""#).sort == expected)
    }

    @Test func anUnknownSortDisplaysAsManualButRoundTripsRaw() throws {
        let section = try Self.decode(#","sort":"popularity""#)

        #expect(section.sort == .unknown("popularity"))
        #expect(section.sort.effective == .manual)
        #expect(try Self.encodedObject(section)["sort"] as? String == "popularity")
    }

    @Test func everySectionEncodesItsSort() throws {
        let section = LeoAgentSection(id: Self.id, name: "S", density: .rows, sort: .status)
        let object = try Self.encodedObject(section)

        #expect(Set(object.keys) == ["id", "name", "density", "agents", "sort"])
        #expect(object["sort"] as? String == "status")
        #expect(try Self.encodedObject(LeoAgentSection(id: Self.id, name: "S", density: .rows))["sort"] as? String == "manual")
    }

    @Test func thePutBodyCarriesEachSectionsSort() throws {
        let sections = [LeoAgentSection(id: Self.id, name: "S", density: .rows, sort: .name)]
        let body = try JSONEncoder().encode(LeoSectionLayoutPutBody(baseRev: 3, sections: sections))
        let object = try #require(try JSONSerialization.jsonObject(with: body) as? [String: Any])
        let first = try #require((object["sections"] as? [[String: Any]])?.first)

        #expect(first["sort"] as? String == "name")
    }

    @Test func theSelectableModesAreTheFiveInMenuOrder() {
        #expect(LeoSectionSort.selectable == [.manual, .name, .activity, .status, .created])
    }
}
