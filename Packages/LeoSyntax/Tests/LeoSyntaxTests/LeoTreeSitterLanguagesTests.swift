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
}
