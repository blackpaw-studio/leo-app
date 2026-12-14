import Foundation

/// One presence request the controller should send to a host.
public enum LeoPresenceCommand: Hashable, Sendable {
    case put(LeoHostID)
    case delete(LeoHostID)
}

/// Decides which hosts get a presence PUT or DELETE. Pure: the caller supplies
/// a monotonic `now`, whether the Mac is present, and the connected hosts.
public struct LeoPresenceHeartbeat: Sendable, Equatable {
    /// When each host last received a PUT attempt. The interval counts from the
    /// attempt whether or not it succeeded: the TTL tolerates one miss.
    private var lastPut: [LeoHostID: TimeInterval] = [:]

    public init() {}

    public mutating func step(
        now: TimeInterval, isPresent: Bool, connected: Set<LeoHostID>
    ) -> [LeoPresenceCommand] {
        guard isPresent else {
            // Hosts that have gone away can't be told; their TTL covers them.
            let held = lastPut.keys.filter(connected.contains)
            lastPut = [:]
            return held.map(LeoPresenceCommand.delete)
        }
        lastPut = lastPut.filter { connected.contains($0.key) }
        let due = connected.filter { host in
            lastPut[host].map { now - $0 >= LeoPresencePolicy.heartbeatInterval } ?? true
        }
        for host in due { lastPut[host] = now }
        return due.map(LeoPresenceCommand.put)
    }

    /// The earliest moment a host is due another PUT; nil when nothing was PUT.
    public var nextDeadline: TimeInterval? {
        lastPut.values.min().map { $0 + LeoPresencePolicy.heartbeatInterval }
    }
}
