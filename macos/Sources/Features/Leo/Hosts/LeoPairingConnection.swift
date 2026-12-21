import CryptoKit
import Foundation
import LeoKit

/// How a machine is reached, as the pairing coordinator's connection key: a
/// device token is only offered over the connection it was paired over, so a
/// Machine that keeps its name but moves to another SSH target or socket
/// never sends its old daemon's token to the new one.
enum LeoPairingConnection {
    /// The fields that decide which daemon answers. The name and the enabled
    /// flag do not: a rename is a different host id (its own token) and a
    /// disabled machine is not connected at all.
    static func fingerprint(for host: LeoHostID, configuration: LeoHostConfiguration?, localSocketPath: String) -> String? {
        let parts: [String]
        switch host {
        case .local:
            parts = ["local", localSocketPath]
        case .remote:
            guard let configuration else { return nil }
            parts = [
                "remote", configuration.id.uuidString, configuration.sshTarget, configuration.identityFile ?? "",
                configuration.remoteLeoPath, configuration.remoteSocketPath,
            ]
        }
        let digest = SHA256.hash(data: Data(parts.joined(separator: "\u{1F}").utf8))
        return digest.map { String(format: "%02x", $0) }.joined()
    }
}
