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
        let titled = ranked.map { (title: $0.item.entry.symbolKind.groupTitle, item: $0.item) }
        return LeoSymbolKind.orderedGroupTitles(of: Set(titled.map(\.title))).map { title in
            Section(title: title, items: titled.filter { $0.title == title }.map(\.item))
        }
    }

    private static func item(_ entry: LeoJumpBar.OutlineEntry, indices: [Int]) -> Item {
        Item(entry: entry, title: title(of: entry), nameIndices: indices)
    }

    /// The signature from the name on, without its opening brace or trailing colon; the name
    /// alone when the signature doesn't hold it. The name is where the symbol's own range says;
    /// without one, the first match that is a whole identifier (the `f` of `def f()` is not the one
    /// in `def`, and the type `Read` in `func (r *Read) Read()` is not the method).
    static func title(of entry: LeoJumpBar.OutlineEntry) -> String {
        let signature = entry.signature as NSString
        guard let start = nameStart(of: entry, in: signature) else { return entry.name }
        var title = droppingBody(signature.substring(from: start)).trimmingCharacters(in: .whitespaces)
        // Swift, JavaScript and the like open a body with `{`; Python with `:`.
        if title.hasSuffix("{") || title.hasSuffix(":") {
            title = String(title.dropLast()).trimmingCharacters(in: .whitespaces)
        }
        return title.isEmpty ? entry.name : title
    }

    /// `text` without a trailing body: a final unmatched `{` (the body opens on this line), or a
    /// final balanced `{…}` group matched backwards (`init() {}`, `struct S { var x = 0 }`).
    /// Braces anywhere else (generic constraints, `interface{}`, string literals) stay.
    private static func droppingBody(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        if trimmed.hasSuffix("{") { return String(trimmed.dropLast()) }
        guard trimmed.hasSuffix("}") else { return text }
        var depth = 0
        for index in trimmed.indices.reversed() {
            switch trimmed[index] {
            case "}": depth += 1
            case "{":
                depth -= 1
                if depth == 0 { return String(trimmed[..<index]) }
            default: break
            }
        }
        return text
    }

    private static func nameStart(of entry: LeoJumpBar.OutlineEntry, in signature: NSString) -> Int? {
        if let range = entry.nameInSignature, NSMaxRange(range) <= signature.length,
           signature.substring(with: range) == entry.name {
            return range.location
        }
        var search = NSRange(location: 0, length: signature.length)
        while search.length > 0 {
            let found = signature.range(of: entry.name, options: [], range: search)
            guard found.location != NSNotFound else { return nil }
            if isWholeIdentifier(found, in: signature) { return found.location }
            let next = found.location + 1
            search = NSRange(location: next, length: signature.length - next)
        }
        return nil
    }

    private static func isWholeIdentifier(_ range: NSRange, in text: NSString) -> Bool {
        func isIdentifier(_ unit: unichar) -> Bool {
            guard let scalar = UnicodeScalar(unit) else { return false }
            return CharacterSet.alphanumerics.contains(scalar) || scalar == "_" || scalar == "$"
        }
        let before = range.location > 0 ? text.character(at: range.location - 1) : nil
        let afterIndex = NSMaxRange(range)
        let after = afterIndex < text.length ? text.character(at: afterIndex) : nil
        return !(before.map(isIdentifier) ?? false) && !(after.map(isIdentifier) ?? false)
    }
}
