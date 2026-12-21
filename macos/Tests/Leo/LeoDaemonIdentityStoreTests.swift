import Foundation
import LeoKit
import Testing

@testable import Ghostty

struct LeoDaemonIdentityStoreTests {
    @Test func roundTripsADaemonIDPerHost() {
        let store = LeoDaemonIdentityStore(defaults: LeoInMemoryDefaults())
        store.setDaemonID("d-local", for: .local)
        store.setDaemonID("d-studio", for: .remote("Studio"))

        #expect(store.daemonID(for: .local) == "d-local")
        #expect(store.daemonID(for: .remote("studio")) == "d-studio")
        #expect(store.daemonID(for: .remote("other")) == nil)
    }

    @Test func removingAHostClearsOnlyItsEntry() {
        let store = LeoDaemonIdentityStore(defaults: LeoInMemoryDefaults())
        store.setDaemonID("d-local", for: .local)
        store.setDaemonID("d-studio", for: .remote("studio"))

        store.remove(.remote("studio"))

        #expect(store.daemonID(for: .remote("studio")) == nil)
        #expect(store.daemonID(for: .local) == "d-local")
    }

    @Test func roundTripsTheConnectionAPairingWasMadeOverPerHost() {
        let store = LeoDaemonIdentityStore(defaults: LeoInMemoryDefaults())
        store.setConnection("conn-a", for: .remote("Studio"))

        #expect(store.connection(for: .remote("studio")) == "conn-a")
        #expect(store.connection(for: .local) == nil)
    }

    @Test func removingAHostClearsItsConnectionToo() {
        let store = LeoDaemonIdentityStore(defaults: LeoInMemoryDefaults())
        store.setDaemonID("d", for: .remote("studio"))
        store.setConnection("conn-a", for: .remote("studio"))
        store.setConnection("conn-local", for: .local)

        store.remove(.remote("studio"))

        #expect(store.connection(for: .remote("studio")) == nil)
        #expect(store.connection(for: .local) == "conn-local")
    }

    @Test func theIDsLiveBesideTheHostListNotInsideIt() {
        let defaults = LeoInMemoryDefaults()
        LeoDaemonIdentityStore(defaults: defaults).setDaemonID("d", for: .local)
        #expect(defaults.data(forKey: LeoHostStore.key) == nil)
        #expect(defaults.dictionary(forKey: "leo.hosts.daemonIDs") != nil)
    }
}
