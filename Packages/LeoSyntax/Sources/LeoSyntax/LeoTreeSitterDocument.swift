import Foundation
import SwiftTreeSitter
import SwiftTreeSitterLayer
import TreeSitterClient

/// One document's tree-sitter parse, kept current across edits (Neon's
/// `TreeSitterClient`: incremental, parsed off the main actor, with language
/// injection for Markdown). The editor draws `highlights(in:)` for what is
/// on screen and asks again when `onInvalidate` says text changed colour.
///
/// Folding (`foldRanges`) is deferred to M2. `symbols()` and
/// `enclosingSymbols(at:)` run the grammar's `tags.scm` over a fresh parse of
/// the text (the jump bar and outline ask on demand, not per keystroke).
@MainActor
public final class LeoTreeSitterDocument {
    /// A coloured range. `token` is nil for a capture the theme draws plain,
    /// which still overrides an earlier colour over the same text.
    public struct Highlight: Equatable, Sendable {
        public let range: NSRange
        public let token: LeoSyntaxToken?

        public init(range: NSRange, token: LeoSyntaxToken?) {
            self.range = range
            self.token = token
        }
    }

    /// A named declaration (a type, function, ...), from `tags.scm`: `kind` is the
    /// capture's suffix (`class`, `interface`, `method`, `function`, `property`, ...).
    public struct Symbol: Equatable, Sendable {
        public let name: String
        public let kind: String
        public let line: Int

        public init(name: String, kind: String, line: Int) {
            self.name = name
            self.kind = kind
            self.line = line
        }
    }

    private let client: TreeSitterClient
    private let tagsLanguage: Language
    private let tagsQuery: Query?
    private let content: @MainActor () -> String

    /// nil when the grammar or its queries can't be loaded or the parser
    /// refuses the language. `content` returns the document's current text.
    /// `length` is the text's length in UTF-16 units, for a host that knows
    /// it without building the string (nil: asks `content`, which copies it).
    /// `onInvalidate` is called with the (current) ranges whose highlights
    /// may have changed.
    public init?(
        language: LeoSyntaxLanguage,
        fileExtension: String?,
        content: @escaping @MainActor () -> String,
        length: (@MainActor () -> Int)? = nil,
        onInvalidate: @escaping @MainActor (IndexSet) -> Void
    ) {
        guard let configuration = LeoTreeSitterLanguages.configuration(for: language, fileExtension: fileExtension) else { return nil }
        self.content = content
        tagsLanguage = configuration.language
        tagsQuery = configuration.queries[.custom("tags")]
        let inline = language == .markdown ? LeoTreeSitterLanguages.markdownInlineConfiguration() : nil
        let languageProvider: LanguageLayer.LanguageProvider = { name in
            name == "markdown_inline" ? inline : nil
        }
        do {
            client = try TreeSitterClient(
                rootLanguageConfig: configuration,
                configuration: .init(
                    languageProvider: languageProvider,
                    contentProvider: { LanguageLayer.Content(string: content(), limit: $0) },
                    contentSnapshopProvider: { LanguageLayer.ContentSnapshot(string: content(), limit: $0) },
                    // Neon calls this from `RangeProcessor.contentLength` (didChangeContent
                    // and processing), `RangeValidator`'s `currentLength` and
                    // `UnversionableContent.length(for:)` (the sublayer validator's
                    // closures). `TreeSitterClient` is `@MainActor` and passes
                    // `isolation: MainActor.shared` to all three, so each runs on
                    // the main actor; re-check if a Neon bump drops that.
                    lengthProvider: { MainActor.assumeIsolated { length?() ?? content().utf16.count } },
                    invalidationHandler: { set in MainActor.assumeIsolated { onInvalidate(set) } },
                    locationTransformer: { _ in nil }
                )
            )
        } catch {
            return nil
        }
    }

    /// Call before the edit lands, with the range it replaces.
    public func willChange(in range: NSRange) {
        client.willChangeContent(in: range)
    }

    /// Call after the edit: `range` is the range the edit replaced (in the
    /// text before it), `delta` the change in length.
    public func didChange(in range: NSRange, delta: Int) {
        client.didChangeContent(in: range, delta: delta)
    }

    /// The highlights in `range` if the parse is current, else nil (ask
    /// `highlights(in:)`). Throws when the query fails.
    public func highlightsIfReady(in range: NSRange) throws -> [Highlight]? {
        guard let named = try client.highlights(in: range, provider: text) else { return nil }
        return Self.highlights(from: named)
    }

    /// The highlights in `range`, waiting for the parse to catch up. Throws
    /// when the query fails.
    public func highlights(in range: NSRange) async throws -> [Highlight] {
        Self.highlights(from: try await client.highlights(in: range, provider: text))
    }

    /// The file's declarations in source order. Properties declared inside a function
    /// (locals) are left out.
    public func symbols() -> [Symbol] {
        let all = definitions()
        let bodies = all.filter { Self.isCallable($0.symbol.kind) }.map(\.range)
        return all
            .filter { definition in
                definition.symbol.kind != "property" || !bodies.contains { NSIntersectionRange($0, definition.range) == definition.range }
            }
            .map(\.symbol)
    }

    /// The declarations around `offset`, outermost first (`[type, method]`); never a property.
    public func enclosingSymbols(at offset: Int) -> [Symbol] {
        definitions()
            .filter { $0.symbol.kind != "property" && NSLocationInRange(offset, $0.range) }
            .map(\.symbol)
    }

    private struct Definition {
        let symbol: Symbol
        let range: NSRange
    }

    /// The declaration node a name belongs to: its parent, or the parent's when that is only a
    /// `pattern` (a property's name) wrapper.
    private static func declaration(containing name: Node) -> Node {
        guard let parent = name.parent else { return name }
        if parent.nodeType == "pattern", let outer = parent.parent { return outer }
        return parent
    }

    private static func isCallable(_ kind: String) -> Bool { kind == "function" || kind == "method" }

    /// A node tagged as both `method` and `function` (a method also matches the general function
    /// pattern) counts once, as the more specific.
    private static let kindRank = ["method": 2, "function": 1]

    private func definitions() -> [Definition] {
        guard let tagsQuery else { return [] }
        let parser = Parser()
        guard (try? parser.setLanguage(tagsLanguage)) != nil else { return [] }
        let source = content()
        guard let tree = parser.parse(source) else { return [] }
        let nsSource = source as NSString
        // tags.scm wraps some patterns in an enclosing node (a method's pattern is captured on its
        // class), so a symbol is identified by its name and its range is the declaration the
        // name sits in.
        var byName: [NSRange: Definition] = [:]
        for match in tagsQuery.execute(in: tree) {
            guard let tag = match.captures.first(where: { $0.name?.hasPrefix("definition.") == true }),
                  let name = match.captures(named: "name").first, let tagName = tag.name,
                  NSMaxRange(name.range) <= nsSource.length else { continue }
            let kind = String(tagName.dropFirst("definition.".count))
            let declaration = Self.declaration(containing: name.node)
            let definition = Definition(
                symbol: Symbol(
                    name: nsSource.substring(with: name.range), kind: kind, line: Int(declaration.pointRange.lowerBound.row)),
                range: declaration.range)
            if let existing = byName[name.range], Self.kindRank[existing.symbol.kind, default: 0] >= Self.kindRank[kind, default: 0] { continue }
            byName[name.range] = definition
        }
        return byName.values.sorted { ($0.range.location, -$0.range.length) < ($1.range.location, -$1.range.length) }
    }

    private var text: TreeSitterClient.TextProvider {
        content().predicateTextProvider
    }

    private static func highlights(from named: [NamedRange]) -> [Highlight] {
        named.compactMap { range in
            guard range.range.length > 0 else { return nil }
            switch LeoSyntaxCaptureMap.resolve(range.name) {
            case .token(let token): return Highlight(range: range.range, token: token)
            case .plain: return Highlight(range: range.range, token: nil)
            // A hint (`@spell`) or an unknown name says nothing about colour:
            // it must not reset what a specific capture on the same text painted.
            case .ignored, .unmapped: return nil
            }
        }
    }
}
