import Foundation
import Testing

@testable import LeoKit

struct LeoAgentSpawnedAtTests {
    @Test func decodesSpawnedAtWhenPresent() throws {
        let json = #"{"name":"a","spawned_at":"2026-12-01T10:00:00Z","started_at":"2026-12-02T09:00:00Z"}"#
        let agent = try JSONDecoder().decode(LeoAgent.self, from: Data(json.utf8))

        #expect(agent.spawnedAt == "2026-12-01T10:00:00Z")
        #expect(agent.startedAt == "2026-12-02T09:00:00Z")
    }

    @Test func spawnedAtIsNilFromOlderDaemons() throws {
        let agent = try JSONDecoder().decode(LeoAgent.self, from: Data(#"{"name":"a"}"#.utf8))
        #expect(agent.spawnedAt == nil)
    }
}
