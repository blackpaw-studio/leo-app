import Foundation

/// Request deadlines for a daemon reached over a slow or jittery link (an
/// SSH-tunnelled machine). Generous on purpose: one slow answer is latency,
/// not an outage, so these are fixed values with no RTT-adaptive logic.
public enum LeoConnectionTimeouts {
    /// A `/health` probe.
    public static let health: TimeInterval = 5
    /// Agent list and `/state` fetches.
    public static let listAndState: TimeInterval = 15
    /// Leo Chat requests that are not mutations or transfers, for the Mac's
    /// tunnelled machines (the client's own default, shared with iOS, is 10 s).
    public static let chat: TimeInterval = 15
    /// How long a new tunnel gets to turn healthy.
    public static let tunnelReadiness: Duration = .seconds(20)
}
