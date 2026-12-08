import Foundation

/// Go to Symbol's list (spec 03b): the file's symbols filtered by the text after `@`, ranked,
/// and grouped by kind. Pure, so iOS builds it too.
public enum LeoSymbolFilter {
    public struct Item: Equatable, Sendable {
        public let entry: LeoJumpBar.OutlineEntry
        /// What the row shows: the declaration from the symbol's name on (`close(_ id: ID)`).
        public let title: String
        /// UTF-16 offsets into `title` of the characters the query matched.
        public let nameIndices: [Int]

        public init(entry: LeoJumpBar.OutlineEntry, title: String, nameIndices: [Int]) {
            self.entry = entry
            self.title = title
            self.nameIndices = nameIndices
        }
    }

    public struct Section: Equatable, Sendable {
        public let title: String
        public let items: [Item]
    }

    /// Matches are fuzzy over the symbol's name and ranked best first inside each group (ties
    /// keep source order); an empty query keeps everything in source order. Groups follow
    /// `LeoSymbolKind.groupOrder`, then any other by name.
    public static func sections(_ entries: [LeoJumpBar.OutlineEntry], query: String) -> [Section] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matched: [(position: Int, item: Item, score: Int)] = entries.enumerated().compactMap { position, entry in
            guard !text.isEmpty else { return (position, item(entry, indices: []), 0) }
            guard let match = LeoPathFuzzyMatcher.score(query: text, path: entry.name) else { return nil }
            return (position, item(entry, indices: match.nameIndices), match.score)
        }
        let ranked = text.isEmpty ? matched : matched.sorted { ($1.score, $0.position) < ($0.score, $1.position) }
        let titled = ranked.map { (title: LeoSymbolKind.from(captureKind: $0.item.entry.kind).groupTitle, item: $0.item) }
        return LeoSymbolKind.orderedGroupTitles(of: Set(titled.map(\.title))).map { title in
            Section(title: title, items: titled.filter { $0.title == title }.map(\.item))
        }
    }

    private static func item(_ entry: LeoJumpBar.OutlineEntry, indices: [Int]) -> Item {
        Item(entry: entry, title: title(of: entry), nameIndices: indices)
    }

    /// The signature from the name on, without its opening brace; the name alone when the
    /// signature doesn't hold it.
    static func title(of entry: LeoJumpBar.OutlineEntry) -> String {
        guard let found = entry.signature.range(of: entry.name) else { return entry.name }
        var title = entry.signature[found.lowerBound...].trimmingCharacters(in: .whitespaces)
        // Swift, JavaScript and the like open a body with `{`; Python with `:`.
        if title.hasSuffix("{") || title.hasSuffix(":") {
            title = String(title.dropLast()).trimmingCharacters(in: .whitespaces)
        }
        return title.isEmpty ? entry.name : title
    }
}
