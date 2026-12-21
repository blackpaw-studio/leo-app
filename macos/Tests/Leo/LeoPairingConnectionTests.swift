import Foundation
import LeoKit
import Testing

@testable import Ghostty

struct LeoPairingConnectionTests {
    private static let id = UUID(uuidString: "00000000-0000-0000-0000-000000000009") ?? UUID()
    private static let studio = LeoHostConfiguration(id: id, name: "Studio", sshTarget: "evan@studio", remoteSocketPath: "/run/leo.sock")

    private func fingerprint(_ configuration: LeoHostConfiguration?) -> String? {
        LeoPairingConnection.fingerprint(for: .remote("Studio"), configuration: configuration, localSocketPath: "/local.sock")
    }

    @Test func aMachineKeepsItsConnectionAcrossARenameAndADisable() {
        let base = fingerprint(Self.studio)
        let renamed = LeoHostConfiguration(
            id: Self.id, name: "Studio 2", sshTarget: "evan@studio", remoteSocketPath: "/run/leo.sock", isEnabled: false
        )
        #expect(base != nil)
        #expect(fingerprint(renamed) == base)
    }

    @Test(arguments: [
        LeoHostConfiguration(id: id, name: "Studio", sshTarget: "evan@other", remoteSocketPath: "/run/leo.sock"),
        LeoHostConfiguration(id: id, name: "Studio", sshTarget: "evan@studio:2222", remoteSocketPath: "/run/leo.sock"),
        LeoHostConfiguration(id: id, name: "Studio", sshTarget: "evan@studio", remoteSocketPath: "/run/other.sock"),
        LeoHostConfiguration(id: id, name: "Studio", sshTarget: "evan@studio", identityFile: "/k", remoteSocketPath: "/run/leo.sock"),
        LeoHostConfiguration(id: id, name: "Studio", sshTarget: "evan@studio", remoteLeoPath: "/x/leo", remoteSocketPath: "/run/leo.sock"),
        LeoHostConfiguration(name: "Studio", sshTarget: "evan@studio", remoteSocketPath: "/run/leo.sock"),
    ])
    func changingHowAMachineIsReachedChangesItsConnection(_ changed: LeoHostConfiguration) {
        #expect(fingerprint(changed) != fingerprint(Self.studio))
    }

    @Test func aMachineWithNoConfigurationHasNoConnectionToBindTo() {
        #expect(fingerprint(nil) == nil)
    }

    @Test func thisMacIsBoundToItsSocket() {
        let a = LeoPairingConnection.fingerprint(for: .local, configuration: nil, localSocketPath: "/a.sock")
        let b = LeoPairingConnection.fingerprint(for: .local, configuration: nil, localSocketPath: "/b.sock")
        #expect(a != nil && a != b)
    }
}
