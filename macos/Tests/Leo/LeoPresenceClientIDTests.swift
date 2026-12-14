import Foundation
import Testing

@testable import Ghostty

struct LeoPresenceClientIDTests {
    @Test func idIsStableAcrossLoads() {
        let defaults = LeoInMemoryDefaults()
        #expect(LeoPresenceClientID.load(from: defaults) == LeoPresenceClientID.load(from: defaults))
    }

    @Test func idPersistsInDefaults() {
        let defaults = LeoInMemoryDefaults()
        let id = LeoPresenceClientID.load(from: defaults)
        #expect(defaults.string(forKey: LeoPresenceClientID.defaultsKey) == id.uuidString.lowercased())
    }

    @Test func malformedStoredValueIsRegenerated() {
        let defaults = LeoInMemoryDefaults()
        defaults.set("not-a-uuid", forKey: LeoPresenceClientID.defaultsKey)
        let id = LeoPresenceClientID.load(from: defaults)
        #expect(defaults.string(forKey: LeoPresenceClientID.defaultsKey) == id.uuidString.lowercased())
        #expect(LeoPresenceClientID.load(from: defaults) == id)
    }
}
