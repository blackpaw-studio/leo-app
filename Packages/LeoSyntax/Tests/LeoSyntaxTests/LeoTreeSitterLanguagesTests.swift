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
}
