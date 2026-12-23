/// How many dispatches an agent lists, how many of them are running, and
/// which of the two numbers stands for it.
public struct LeoDispatchCount: Equatable, Sendable {
    public enum Badge: Equatable, Sendable {
        case running(Int)
        /// Shown when none are running: idle, settling, queued or stalled.
        case listed(Int)
    }

    public let running: Int
    public let listed: Int

    public init(_ dispatches: [LeoDispatch]) {
        running = dispatches.filter(\.isCountedAsRunning).count
        listed = dispatches.count
    }

    /// Nil when nothing is listed.
    public var badge: Badge? {
        if running > 0 { return .running(running) }
        return listed > 0 ? .listed(listed) : nil
    }

    /// "4 of 7 running", "1 running" when all are, "2 open" when none is.
    public var summary: String {
        if running == 0 { return "\(listed) open" }
        return running == listed ? "\(running) running" : "\(running) of \(listed) running"
    }

    /// What VoiceOver reads: "4 dispatches running", "1 dispatch open".
    public var spoken: String? {
        switch badge {
        case .running(let count): "\(Self.dispatches(count)) running"
        case .listed(let count): "\(Self.dispatches(count)) open"
        case nil: nil
        }
    }

    private static func dispatches(_ count: Int) -> String {
        "\(count) dispatch\(count == 1 ? "" : "es")"
    }
}

extension LeoDispatch {
    /// Running now; a stalled one reads as stalled, not running.
    public var isCountedAsRunning: Bool { status == "running" && !stalled }
}
