import Foundation
import SwiftTreeSitter
import SwiftTreeSitterLayer
import TreeSitterClient

/// One document's tree-sitter parse, kept current across edits (Neon's
/// `TreeSitterClient`: incremental, parsed off the main actor, with language
/// injection for Markdown). The editor draws `highlights(in:)` for what is
/// on screen and asks again when `onInvalidate` says text changed colour.
///
/// `foldRanges(in:)` (LeoTreeSitterDocument+Folds.swift) and `outline()` run the grammar's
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
        public let nameRange: NSRange
        /// The name of the innermost definition around this one that can hold members.
        public let container: String?
        /// The capture kind of that definition (`class`, `function`, ...): a `function` in a `class` is a method.
        public let containerKind: String?
        public let signature: String
        /// Where `name` sits in `signature` (UTF-16), nil when the signature line doesn't hold it
        /// (a name on a later line, or past the signature's length limit).
        public let nameInSignature: NSRange?

        public init(
            name: String, kind: String, line: Int,
            nameRange: NSRange = NSRange(location: 0, length: 0), container: String? = nil, containerKind: String? = nil,
            signature: String = "", nameInSignature: NSRange? = nil
        ) {
            self.name = name
            self.kind = kind
            self.line = line
            self.nameRange = nameRange
            self.container = container
            self.containerKind = containerKind
            self.signature = signature
            self.nameInSignature = nameInSignature
        }
    }

    private let client: TreeSitterClient
    private let tagsLanguage: Language
    private let tagsQuery: Query?
    let content: @MainActor () -> String
    /// What `foldRanges` parses with (the grammar, its `folds.scm` if any, and which language it is).
    let foldSource: FoldSource
    /// Bumped by every edit: an outline or a fold set belongs to the revision it was parsed from.
    var revision = 0
    var cachedFolds: (revision: Int, ranges: [FoldRange])?
    var foldsInFlight: (revision: Int, task: Task<[FoldRange], Never>)?
    /// How many fold parses started (a test counts them).
    internal(set) var foldParseCount = 0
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
    public convenience init?(
        language: LeoSyntaxLanguage,
        fileExtension: String?,
        content: @escaping @MainActor () -> String,
        length: (@MainActor () -> Int)? = nil,
        onInvalidate: @escaping @MainActor (IndexSet) -> Void
    ) {
        guard let configuration = LeoTreeSitterLanguages.configuration(for: language, fileExtension: fileExtension) else { return nil }
        self.init(configuration: configuration, language: language, content: content, length: length, onInvalidate: onInvalidate)
    }

    /// The designated init, for a host that built the `configuration` itself (a test strips its folds query).
    init?(
        configuration: LanguageConfiguration,
        language: LeoSyntaxLanguage,
        content: @escaping @MainActor () -> String,
        length: (@MainActor () -> Int)? = nil,
        onInvalidate: @escaping @MainActor (IndexSet) -> Void
    ) {
        self.content = content
        tagsLanguage = configuration.language
        tagsQuery = configuration.queries[.custom("tags")]
        foldSource = FoldSource(configuration: configuration)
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

    /// The longest a signature runs (a declaration's first line, trimmed).
    private nonisolated static let signatureLimit = 120

    /// A line that is only an attribute (`@discardableResult`, `@available(macOS 14, *)`), not a
    /// declaration that starts with one (`@MainActor final class Tabs {`).
    private nonisolated static func isAttributeOnly(_ line: String) -> Bool {
        line.range(of: #"^@[A-Za-z_][\w.]*(\(.*\))?$"#, options: .regularExpression) != nil
    }

    /// A line that opens an attribute's argument list without closing it (`@available(macOS 14,`).
    private nonisolated static func opensAttributeArguments(_ line: String) -> Bool {
        line.range(of: #"^@[A-Za-z_][\w.]*\("#, options: .regularExpression) != nil && parenthesisBalance(line) > 0
    }

    private nonisolated static func parenthesisBalance(_ line: String) -> Int {
        line.reduce(0) { $0 + ($1 == "(" ? 1 : $1 == ")" ? -1 : 0) }
    }

    /// The declaration's first line that isn't an attribute; a multi-line attribute is skipped to
    /// its closing parenthesis. Falls back to the first line when every line is an attribute.
    /// `start` is where that line's text begins in `source` (UTF-16).
    private nonisolated static func signature(of range: NSRange, in source: NSString) -> (text: String, start: Int) {
        var lines: [(text: String, start: Int)] = []
        source.enumerateSubstrings(in: range, options: [.byLines]) { line, lineRange, _, _ in
            guard let line else { return }
            let trimmed = line.trimmingCharacters(in: .whitespaces)
            let leading = trimmed.isEmpty ? 0 : (line as NSString).range(of: trimmed).location
            lines.append((trimmed, lineRange.location + leading))
        }
        var unclosedParentheses = 0
        for line in lines where !line.text.isEmpty {
            if unclosedParentheses > 0 {
                unclosedParentheses = max(0, unclosedParentheses + parenthesisBalance(line.text))
            } else if opensAttributeArguments(line.text) {
                unclosedParentheses = parenthesisBalance(line.text)
            } else if !isAttributeOnly(line.text) {
                return (String(line.text.prefix(signatureLimit)), line.start)
            }
        }
        return (String((lines.first?.text ?? "").prefix(signatureLimit)), lines.first?.start ?? range.location)
    }

    /// `name`'s place in a signature that begins at `start` in the source; nil when it isn't inside it.
    private nonisolated static func nameInSignature(_ name: NSRange, signature: (text: String, start: Int)) -> NSRange? {
        let local = NSRange(location: name.location - signature.start, length: name.length)
        guard local.location >= 0, NSMaxRange(local) <= (signature.text as NSString).length else { return nil }
        return local
    }

    /// Each definition's innermost enclosing definition that can hold members (never a property
    /// or a constant), by name. `sorted` runs outermost first, as `parse` orders it.
    private nonisolated static func withContainers(_ sorted: [Definition]) -> [Definition] {
        var open: [Definition] = []
        return sorted.map { definition in
            while let last = open.last, NSIntersectionRange(last.range, definition.range) != definition.range { open.removeLast() }
            let container = open.last?.symbol
            if definition.symbol.kind != "property", definition.symbol.kind != "constant" { open.append(definition) }
            return Definition(
                symbol: Symbol(
                    name: definition.symbol.name, kind: definition.symbol.kind, line: definition.symbol.line,
                    nameRange: definition.symbol.nameRange, container: container?.name, containerKind: container?.kind,
                    signature: definition.symbol.signature, nameInSignature: definition.symbol.nameInSignature),
                range: definition.range)
        }
    }

    /// The declaration node a name belongs to: its parent, or the parent's when that is only a
    /// `pattern` (a property's name) wrapper.
    private nonisolated static func declaration(containing name: Node) -> Node {
        guard let parent = name.parent else { return name }
        if parent.nodeType == "pattern", let outer = parent.parent { return outer }
        // Go: `type X struct{}` is a `type_declaration` around its one `type_spec`; a grouped
        // `type ( ... )` keeps each spec as its own declaration.
        if parent.nodeType?.hasSuffix("_spec") == true, let outer = parent.parent, outer.namedChildCount == 1 { return outer }
        return parent
    }

    fileprivate nonisolated static func isCallable(_ kind: String) -> Bool { kind == "function" || kind == "method" }

    /// A node tagged as both `method` and `function` (a method also matches the general function
    /// pattern) counts once, as the more specific.
    private nonisolated static func rank(of kind: String) -> Int {
        switch kind {
        case "method": 3
        case "function": 2
        case "constant", "type": 0
        default: 1
        }
    }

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
            guard NSMaxRange(declaration.range) <= nsSource.length else { continue }
            let signature = Self.signature(of: declaration.range, in: nsSource)
            let definition = Definition(
                symbol: Symbol(
                    name: nsSource.substring(with: name.range), kind: kind, line: Int(declaration.pointRange.lowerBound.row),
                    nameRange: name.range, signature: signature.text,
                    nameInSignature: Self.nameInSignature(name.range, signature: signature)),
                range: declaration.range)
            if let existing = byName[name.range], Self.rank(of: existing.symbol.kind) >= Self.rank(of: kind) { continue }
            byName[name.range] = definition
        }
        let sorted = byName.values.sorted { ($0.range.location, -$0.range.length, $0.symbol.nameRange.location) < ($1.range.location, -$1.range.length, $1.symbol.nameRange.location) }
        return Outline(definitions: Self.withContainers(sorted))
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
