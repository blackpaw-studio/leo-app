import Foundation
import LeoKit

extension LeoRuntime {
    /// What the toolbar's Interrupt and the Agents-menu verbs may do for `row`
    /// (nil: nothing selected, a shell row, or disconnected), the one rule
    /// both read.
    func controlAvailability(for row: LeoAgentRow?) -> LeoAgentControlAvailability {
        LeoAgentControlAvailability(
            row: row, features: row.map { model.features(for: $0.host) } ?? .none, deniedHosts: control.deniedHosts, inFlight: row.flatMap { control.inFlight[$0.id] }
        )
    }
}
