import Foundation
import SwiftTreeSitter
import SwiftTreeSitterLayer
import TreeSitterClient

/// One document's tree-sitter parse, kept current across edits (Neon's
/// `TreeSitterClient`: incremental, parsed off the main actor, with language
/// injection for Markdown). The editor draws `highlights(in:)` for what is
/// on screen and asks again when `onInvalidate` says text changed colour.
///
/// Folding (`foldRanges`) is deferred to M2. `outline()` runs the grammar's
/// `tags.scm` over a parse of a text snapshot, off the main actor, once per
/// buffer revision (the jump bar and outline ask on demand, not per keystroke).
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
    /// Bumped by every edit: an outline belongs to the revision it was parsed from.
    private var revision = 0
    private var cachedOutline: (revision: Int, outline: Outline)?
    private var inFlight: (revision: Int, task: Task<Outline, Never>)?
    /// How many outline parses started (a test counts them).
    private(set) var parseCount = 0
    /// Test hook: runs on the main actor right after the outline's text snapshot is taken.
    public var didSnapshot: (@MainActor () -> Void)?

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
        revision += 1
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

    /// The file's declarations, as of one buffer revision.
    public struct Outline: Sendable {
        public static let empty = Outline(definitions: [])

        fileprivate let definitions: [Definition]

        /// The declarations in source order. Properties declared inside a function (locals) are
        /// left out.
        public var symbols: [Symbol] {
            let bodies = definitions.filter { LeoTreeSitterDocument.isCallable($0.symbol.kind) }.map(\.range)
            return definitions
                .filter { definition in
                    definition.symbol.kind != "property" || !bodies.contains { NSIntersectionRange($0, definition.range) == definition.range }
                }
                .map(\.symbol)
        }

        /// The declarations around `offset`, outermost first (`[type, method]`); never a property.
        public func enclosing(at offset: Int) -> [Symbol] {
            definitions
                .filter { $0.symbol.kind != "property" && NSLocationInRange(offset, $0.range) }
                .map(\.symbol)
        }
    }

    /// The outline of the current text, or nil when an edit landed while it was being
    /// parsed (the caller asks again after the next pause). The text is snapshotted here and
    /// parsed on a utility task, once per buffer revision: a caret move reuses the last result.
    public func outline() async -> Outline? {
        let asked = revision
        if let cachedOutline, cachedOutline.revision == asked { return cachedOutline.outline }
        let task: Task<Outline, Never>
        if let inFlight, inFlight.revision == asked {
            task = inFlight.task
        } else {
            task = startParse()
            inFlight = (asked, task)
        }
        didSnapshot?()
        let outline = await task.value
        guard asked == revision else { return nil }
        cachedOutline = (asked, outline)
        if inFlight?.revision == asked { inFlight = nil }
        return outline
    }

    fileprivate struct Definition: Sendable {
        let symbol: Symbol
        let range: NSRange
    }

    /// The declaration node a name belongs to: its parent, or the parent's when that is only a
    /// `pattern` (a property's name) wrapper.
    private nonisolated static func declaration(containing name: Node) -> Node {
        guard let parent = name.parent else { return name }
        if parent.nodeType == "pattern", let outer = parent.parent { return outer }
        return parent
    }

    fileprivate nonisolated static func isCallable(_ kind: String) -> Bool { kind == "function" || kind == "method" }

    /// A node tagged as both `method` and `function` (a method also matches the general function
    /// pattern) counts once, as the more specific.
    private nonisolated static let kindRank = ["method": 2, "function": 1]

    private func startParse() -> Task<Outline, Never> {
        guard let tagsQuery else { return Task { .empty } }
        parseCount += 1
        let source = content()
        let language = tagsLanguage
        return Task.detached(priority: .utility) { Self.parse(source, language: language, query: tagsQuery) }
    }

    private nonisolated static func parse(_ source: String, language: Language, query: Query) -> Outline {
        let parser = Parser()
        guard (try? parser.setLanguage(language)) != nil, let tree = parser.parse(source) else { return .empty }
        let nsSource = source as NSString
        // tags.scm wraps some patterns in an enclosing node (a method's pattern is captured on its
        // class), so a symbol is identified by its name and its range is the declaration the
        // name sits in.
        var byName: [NSRange: Definition] = [:]
        for match in query.execute(in: tree) {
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
        return Outline(definitions: byName.values.sorted { ($0.range.location, -$0.range.length) < ($1.range.location, -$1.range.length) })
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
