import Foundation
import SwiftTreeSitter
import SwiftTreeSitterLayer
import TreeSitterClient

/// One document's tree-sitter parse, kept current across edits (Neon's
/// `TreeSitterClient`: incremental, parsed off the main actor, with language
/// injection for Markdown). The editor draws `highlights(in:)` for what is
/// on screen and asks again when `onInvalidate` says text changed colour.
///
/// Folding (`foldRanges`) is deferred to M2; `symbols()` and
/// `enclosingSymbols(at:)` are stubs until the jump bar fills them.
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

    /// A named declaration (a type, function, ...); filled in by the jump bar.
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

    public func symbols() -> [Symbol] { [] }

    public func enclosingSymbols(at offset: Int) -> [Symbol] { [] }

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
