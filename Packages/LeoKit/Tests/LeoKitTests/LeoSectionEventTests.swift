import Foundation
import Testing

@testable import LeoKit

struct LeoSectionEventTests {
    private static let frame = LeoSSEEvent(
        name: "sidebar_layout_changed",
        data: #"{"seq":1234,"at":"2026-12-01T20:00:00Z","rev":8,"sections":[{"id":"5C1E0000-0000-4000-8000-00000000000A","name":"Assistants","density":"tiles","agents":["home","health"]}]}"#
    )

    @Test func decodesTheContractFrameWithItsFullLayout() {
        let layout = LeoSectionLayout(rev: 8, sections: [
            LeoAgentSection(id: "5C1E0000-0000-4000-8000-00000000000A", name: "Assistants", density: .tiles, agents: ["home", "health"]),
        ])
        #expect(LeoActivityClient.decode(Self.frame) == .sidebarLayoutChanged(seq: 1234, layout: layout))
    }

    @Test func theEventAdvancesTheSequence() throws {
        #expect(try #require(LeoActivityClient.decode(Self.frame)).sequence == 1234)
    }

    @Test func aMalformedFrameStillAdvancesTheSequenceWithoutAGap() {
        let bad = LeoSSEEvent(name: "sidebar_layout_changed", data: #"{"seq":9,"rev":"eight"}"#)
        #expect(LeoActivityClient.decode(bad) == .other(seq: 9, type: "sidebar_layout_changed"))
    }

    @Test func theSidebarLayoutFeatureIsParsedAndAbsentOnOlderDaemons() {
        #expect(LeoDaemonFeatures(["agent_brief", "sidebar_layout"]).contains(.sidebarLayout))
        #expect(!LeoDaemonFeatures(["agent_brief"]).contains(.sidebarLayout))
        #expect(!LeoDaemonFeatures.none.contains(.sidebarLayout))
    }
}
