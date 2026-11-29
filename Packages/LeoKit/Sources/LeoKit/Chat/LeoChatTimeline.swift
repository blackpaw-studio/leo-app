import Foundation

/// One thread's loaded messages, oldest first, for a task filter (nil:
/// everything). Pages and live events merge by id; a message a live event
/// brought while a page request was out wins over that page's older copy.
public struct LeoChatTimeline: Equatable, Sendable {
    public private(set) var messages: [LeoChatMessage] = []
    public private(set) var hasMore = false
    /// Every task name seen in the thread, kept across filter changes for
    /// the filter menu.
    public private(set) var knownTasks: Set<String>
    public let taskFilter: String?
    /// Messages a live event merged since the current page request started.
    private var liveSinceFetch: Set<String> = []
    /// Each loaded message's timestamp by id: finds a message's slot in
    /// `messages` by binary search, so an upsert never scans or re-sorts the
    /// thread.
    private var timestamps: [String: Date] = [:]

    /// A batch larger than this is merged by one sort instead of one insert
    /// per message (an insert shifts the tail of the array).
    private static let insertBatchLimit = 16

    public init(taskFilter: String? = nil, knownTasks: Set<String> = []) {
        self.taskFilter = taskFilter
        self.knownTasks = knownTasks
    }

    public var newest: LeoChatMessage? { messages.last }
    public var oldest: LeoChatMessage? { messages.first }

    public func message(id: String) -> LeoChatMessage? {
        guard let stamp = timestamps[id] else { return nil }
        let position = lowerBound(ts: stamp, id: id)
        return position < messages.count && messages[position].id == id ? messages[position] : nil
    }

    /// Whether `message` is in this thread's view (its agent and filter).
    public func admits(_ message: LeoChatMessage, agent: String) -> Bool {
        message.agent == agent && (taskFilter == nil || message.task == taskFilter)
    }

    /// A page request is starting: live merges from now on outrank it.
    public mutating func beginFetch() { liveSinceFetch = [] }

    public mutating func endFetch() { liveSinceFetch = [] }

    public mutating func mergePage(_ page: LeoChatPage) {
        hasMore = page.hasMore
        merge(page.messages.filter { !liveSinceFetch.contains($0.id) })
        liveSinceFetch = []
    }

    /// A live message; `isFetching` records it so an in-flight page can't
    /// overwrite it with an older copy.
    public mutating func mergeLive(_ message: LeoChatMessage, isFetching: Bool) {
        merge([message])
        if isFetching { liveSinceFetch.insert(message.id) }
    }

    /// Upserts, keeping time order (ties by id: ULIDs sort by time). Within
    /// one batch a later copy of an id wins.
    public mutating func merge(_ incoming: [LeoChatMessage]) {
        guard !incoming.isEmpty else { return }
        for task in incoming.lazy.compactMap(\.task) { knownTasks.insert(task) }
        if incoming.count > Self.insertBatchLimit {
            mergeBulk(incoming)
        } else {
            for message in incoming { upsert(message) }
        }
    }

    private mutating func upsert(_ message: LeoChatMessage) {
        if let oldStamp = timestamps[message.id] {
            let position = lowerBound(ts: oldStamp, id: message.id)
            if oldStamp == message.ts {
                messages[position] = message
                return
            }
            messages.remove(at: position)
        }
        messages.insert(message, at: lowerBound(ts: message.ts, id: message.id))
        timestamps[message.id] = message.ts
    }

    private mutating func mergeBulk(_ incoming: [LeoChatMessage]) {
        var byID = Dictionary(messages.map { ($0.id, $0) }, uniquingKeysWith: { _, latest in latest })
        for message in incoming { byID[message.id] = message }
        messages = byID.values.sorted { ($0.ts, $0.id) < ($1.ts, $1.id) }
        timestamps = Dictionary(uniqueKeysWithValues: messages.map { ($0.id, $0.ts) })
    }

    /// The first slot whose `(ts, id)` is not before the given key.
    private func lowerBound(ts: Date, id: String) -> Int {
        var low = 0
        var high = messages.count
        while low < high {
            let mid = (low + high) / 2
            if (messages[mid].ts, messages[mid].id) < (ts, id) { low = mid + 1 } else { high = mid }
        }
        return low
    }
}
