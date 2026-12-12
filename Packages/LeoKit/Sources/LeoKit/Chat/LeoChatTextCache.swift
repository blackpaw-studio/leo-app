import Foundation

/// A per-message value (attributed text, parsed Markdown) by source text, so a
/// row that re-renders (any pane-model change) does not re-parse its Markdown
/// and re-detect its links. Keyed by the text itself, so an edited message
/// never shows stale content. Bounded by entry count and by total UTF-16
/// length, and purged by the system under memory pressure. Safe from any thread.
public final class LeoChatTextCache<Value: Sendable>: @unchecked Sendable {
    private final class Entry {
        let value: Value
        init(_ value: Value) { self.value = value }
    }

    private let storage = NSCache<NSString, Entry>()
    private let build: @Sendable (String) -> Value

    public init(countLimit: Int, totalCostLimit: Int, build: @escaping @Sendable (String) -> Value) {
        storage.countLimit = countLimit
        storage.totalCostLimit = totalCostLimit
        self.build = build
    }

    public func value(_ text: String) -> Value {
        let key = text as NSString
        if let hit = storage.object(forKey: key) { return hit.value }
        let built = build(text)
        storage.setObject(Entry(built), forKey: key, cost: text.utf16.count)
        return built
    }
}

/// The attributed-text flavour the chat rows used before block rendering.
public typealias LeoChatAttributedTextCache = LeoChatTextCache<AttributedString>

extension LeoChatTextCache where Value == AttributedString {
    public func attributed(_ text: String) -> AttributedString { value(text) }
}
