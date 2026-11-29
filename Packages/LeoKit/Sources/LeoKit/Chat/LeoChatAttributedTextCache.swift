import Foundation

/// Attributed message text by source text, so a row that re-renders (any
/// pane-model change) does not re-parse its Markdown and re-detect its links.
/// Keyed by the text itself, so an edited message never shows stale text.
/// Bounded by entry count and by total UTF-16 length, and purged by the
/// system under memory pressure. Safe from any thread.
public final class LeoChatAttributedTextCache: @unchecked Sendable {
    private final class Entry {
        let value: AttributedString
        init(_ value: AttributedString) { self.value = value }
    }

    private let storage = NSCache<NSString, Entry>()
    private let build: @Sendable (String) -> AttributedString

    public init(countLimit: Int, totalCostLimit: Int, build: @escaping @Sendable (String) -> AttributedString) {
        storage.countLimit = countLimit
        storage.totalCostLimit = totalCostLimit
        self.build = build
    }

    public func attributed(_ text: String) -> AttributedString {
        let key = text as NSString
        if let hit = storage.object(forKey: key) { return hit.value }
        let built = build(text)
        storage.setObject(Entry(built), forKey: key, cost: text.utf16.count)
        return built
    }
}
