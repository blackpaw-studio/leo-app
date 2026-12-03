import Foundation
import LeoKit

/// The Mac sidebar's adapter over LeoKit's `LeoAgentControlAvailability`
/// (B-262): maps a `LeoAgentRow` and the host's denied set onto it.
extension LeoAgentControlAvailability {
    init(row: LeoAgentRow?, features: LeoDaemonFeatures, deniedHosts: Set<LeoHostID>, inFlight: LeoControlVerb?) {
        self.init(
            features: features, isDenied: row.map { deniedHosts.contains($0.host) } ?? false, status: row?.status,
            activity: row?.activity ?? .unknown, isMoved: row?.movedTo != nil, inFlight: inFlight
        )
    }
}
