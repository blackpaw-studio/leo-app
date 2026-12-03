import Foundation
import Testing

@testable import LeoKit

struct LeoSectionStyleDecodingTests {
    private static let id = "5C1E0000-0000-4000-8000-000000000001"

    private static func decode(density: String = "tiles", style: String? = nil) throws -> LeoAgentSection {
        let styleField = style.map { #","style":"\#($0)""# } ?? ""
        let json = #"{"id":"\#(id)","name":"S","density":"\#(density)"\#(styleField),"agents":["a"]}"#
        return try JSONDecoder().decode(LeoAgentSection.self, from: Data(json.utf8))
    }

    private static func encodedObject(_ section: LeoAgentSection) throws -> [String: Any] {
        let data = try JSONEncoder().encode(section)
        return try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
    }

    @Test func noStyleFollowsTheDensityAndIsNotSupported() throws {
        let tiles = try Self.decode(density: "tiles")
        #expect(tiles.style == .tiles)
        #expect(!tiles.supportsStyle)
        #expect(try Self.decode(density: "rows").style == .rows)
    }

    @Test func anEmptyStyleFollowsTheDensityAndIsSupported() throws {
        let section = try Self.decode(density: "tiles", style: "")
        #expect(section.style == .tiles)
        #expect(section.supportsStyle)
    }

    @Test(arguments: [("compact", LeoSectionStyle.compact), ("chips", .chips), ("focus", .focus)])
    func eachKnownStyleDecodesToItself(raw: String, expected: LeoSectionStyle) throws {
        let section = try Self.decode(density: expected.fallbackDensity.rawValue, style: raw)
        #expect(section.style == expected)
        #expect(section.supportsStyle)
    }

    @Test func anUnknownStyleDisplaysAsItsDensityButRoundTripsRaw() throws {
        let section = try Self.decode(density: "tiles", style: "cards")
        #expect(section.style == .tiles)
        #expect(try Self.encodedObject(section)["style"] as? String == "cards")
    }

    @Test func anUnknownDensityReadsAsRowsWithoutThrowingAndRoundTripsRaw() throws {
        let section = try Self.decode(density: "grid")
        #expect(section.density == .rows)
        #expect(section.style == .rows)
        #expect(try Self.encodedObject(section)["density"] as? String == "grid")
    }

    @Test func encodingOmitsStyleWhenTheDaemonSentNone() throws {
        let object = try Self.encodedObject(Self.decode(density: "tiles"))
        #expect(Set(object.keys) == ["id", "name", "density", "sort", "agents"])
    }

    @Test func encodingSendsAnEmptyStyleWhenTheDaemonSentOne() throws {
        let object = try Self.encodedObject(Self.decode(density: "tiles", style: ""))
        #expect(object["style"] as? String == "")
    }

    @Test func aDecodeEncodeRoundTripIsLossless() throws {
        let section = try Self.decode(density: "grid", style: "cards")
        let data = try JSONEncoder().encode(section)
        #expect(try JSONDecoder().decode(LeoAgentSection.self, from: data) == section)
    }
}
