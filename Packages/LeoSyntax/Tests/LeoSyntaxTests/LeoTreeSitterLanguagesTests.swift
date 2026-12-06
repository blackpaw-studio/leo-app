import Foundation
import SwiftTreeSitter
import Testing

@testable import LeoSyntax

@Suite("LeoTreeSitterLanguages")
struct LeoTreeSitterLanguagesTests {
    @Test("every v1 grammar loads with its highlights query")
    func everyV1GrammarLoadsWithItsHighlightsQuery() throws {
        #expect(LeoSyntaxLanguage.allCases.count == 12)
        for language in LeoSyntaxLanguage.allCases {
            let configuration = try #require(
                LeoTreeSitterLanguages.configuration(for: language, fileExtension: nil),
                "\(language) has no configuration")
            let parser = Parser()
            try parser.setLanguage(configuration.language)
            #expect(configuration.queries[.highlights] != nil, "\(language) highlights query missing")
        }
    }

    /// A query that loads can still match nothing (wrong node names for the
    /// grammar version), so each language colours a short sample.
    private static let samples: [(LeoSyntaxLanguage, String)] = [
        (.swift, "let name = \"leo\" // c\n"),
        (.zig, "const name = \"leo\"; // c\n"),
        (.go, "package main\nvar name = \"leo\" // c\n"),
        (.python, "def name():\n    return \"leo\"  # c\n"),
        (.javascript, "const name = \"leo\" // c\n"),
        (.typescript, "const name: string = \"leo\" // c\n"),
        (.json, "{\"name\": \"leo\", \"n\": 1}\n"),
        (.markdown, "# Title\n\nsome `code` here\n"),
        (.shell, "echo \"leo\" # c\n"),
        (.yaml, "name: leo # c\n"),
        (.toml, "name = \"leo\" # c\n"),
        (.c, "int main(void) { return 0; } // c\n"),
    ]

    @MainActor
    @Test("every language colours a sample", arguments: samples.map(\.0))
    func everyLanguageColoursASample(language: LeoSyntaxLanguage) async throws {
        let source = try #require(Self.samples.first { $0.0 == language }?.1)
        let document = try #require(LeoTreeSitterDocument(
            language: language, fileExtension: nil, content: { source }, onInvalidate: { _ in }))
        document.didChange(in: NSRange(location: 0, length: 0), delta: source.utf16.count)

        let highlights = try await document.highlights(in: NSRange(location: 0, length: source.utf16.count))

        #expect(highlights.contains { $0.token != nil }, "\(language) produced no coloured capture")
    }

    @Test("a grammar bundle that isn't there means no queries, not a crash")
    func missingBundleHasNoQueries() {
        #expect(LeoTreeSitterLanguages.queriesURL(inBundleNamed: "NoSuchGrammar_NoSuchGrammar") == nil)
        #expect(LeoTreeSitterLanguages.queriesURL(inBundleNamed: "LeoSyntax_TreeSitterJavaScript") != nil)
    }

    @Test("tsx files get the TSX grammar, ts files the TypeScript grammar")
    func tsxIsChosenByExtension() throws {
        let tsx = try #require(LeoTreeSitterLanguages.configuration(for: .typescript, fileExtension: "tsx"))
        let ts = try #require(LeoTreeSitterLanguages.configuration(for: .typescript, fileExtension: "ts"))
        #expect(tsx.name == "TSX")
        #expect(ts.name == "TypeScript")
    }

    @Test("markdown has an inline grammar for injection")
    func markdownInlineLoads() throws {
        let inline = try #require(LeoTreeSitterLanguages.markdownInlineConfiguration())
        #expect(inline.queries[.highlights] != nil)
    }

    /// tree-sitter-typescript's own highlights.scm only adds the TS-specific
    /// nodes on top of JavaScript's, so the JS queries have to come with it.
    @MainActor
    @Test("TypeScript and TSX get strings, comments and keywords", arguments: [
        ("ts", "// note\nconst name: string = \"leo\"\n"),
        ("tsx", "// note\nconst view = <div className=\"a\">{\"leo\"}</div>\n"),
    ])
    func typeScriptGetsTheJavaScriptQueries(fileExtension: String, source: String) async throws {
        let document = try #require(LeoTreeSitterDocument(
            language: .typescript, fileExtension: fileExtension, content: { source }, onInvalidate: { _ in }))
        document.didChange(in: NSRange(location: 0, length: 0), delta: source.utf16.count)

        let highlights = try await document.highlights(in: NSRange(location: 0, length: source.utf16.count))

        let tokens = Set(highlights.compactMap(\.token))
        #expect(tokens.isSuperset(of: [.string, .comment, .keyword]), "\(fileExtension) tokens: \(tokens)")
    }

    @Test("a grammar is loaded once it has been asked for")
    func isLoadedAfterConfiguration() {
        _ = LeoTreeSitterLanguages.configuration(for: .toml, fileExtension: nil)
        #expect(LeoTreeSitterLanguages.isLoaded(.toml, fileExtension: nil))
    }

    @Test("Markdown's inline grammar is compiled once")
    func markdownInlineIsCached() throws {
        let first = try #require(LeoTreeSitterLanguages.markdownInlineConfiguration())
        let second = try #require(LeoTreeSitterLanguages.markdownInlineConfiguration())
        #expect(first.queries[.highlights] === second.queries[.highlights])
    }

    @Test("warming Markdown loads the block and the inline grammar")
    func warmingMarkdownLoadsBoth() {
        LeoTreeSitterLanguages.warm(.markdown, fileExtension: "md")
        #expect(LeoTreeSitterLanguages.isLoaded(.markdown, fileExtension: "md"))
    }
}
