import Foundation
import SwiftTreeSitter
import Testing

@testable import LeoSyntax

/// A broken fold query must never cost a grammar its highlighting.
@MainActor
@Suite("LeoFoldQueries")
struct LeoFoldQueriesTests {
    @Test("a fold source that doesn't compile is dropped and the rest still compile")
    func invalidSourceIsDropped() throws {
        let python = try #require(LeoTreeSitterLanguages.configuration(for: .python, fileExtension: nil)).language
        let query = LeoTreeSitterLanguages.compileFoldsQuery(["(no_such_node) @fold", LeoFoldQueries.bracketPattern("[", "]")], language: python)
        #expect(query != nil)
        #expect(LeoTreeSitterLanguages.compileFoldsQuery(["(no_such_node) @fold", "((("], language: python) == nil)
        #expect(LeoTreeSitterLanguages.compileFoldsQuery([], language: python) == nil)
    }

    @Test("a configuration with no fold query still highlights, and has no folds")
    func noFoldQueryLeavesHighlighting() async throws {
        let full = try #require(LeoTreeSitterLanguages.configuration(for: .python, fileExtension: nil))
        var queries = full.queries
        queries[.custom("folds")] = nil
        let stripped = LanguageConfiguration(full.language, name: full.name, queries: queries)
        let source = "def name():\n    return \"leo\"\n"
        let document = try #require(LeoTreeSitterDocument(
            configuration: stripped, language: .python, content: { source }, onInvalidate: { _ in }))
        document.didChange(in: NSRange(location: 0, length: 0), delta: source.utf16.count)

        let highlights = try await document.highlights(in: NSRange(location: 0, length: source.utf16.count))

        #expect(highlights.contains { $0.token != nil })
        #expect(await document.foldRanges(in: nil).isEmpty)
    }

    @Test("Leo's fold queries are not shipped as files in a grammar bundle")
    func pythonBundleShipsNoFoldsFile() throws {
        let queries = try #require(LeoTreeSitterLanguages.queriesURL(inBundleNamed: "LeoSyntax_TreeSitterPython"))
        #expect(!FileManager.default.fileExists(atPath: queries.appendingPathComponent("folds.scm").path))
    }

    @Test("every language but Markdown has a fold query", arguments: LeoSyntaxLanguage.allCases.filter { $0 != .markdown })
    func languagesHaveAFoldQuery(language: LeoSyntaxLanguage) throws {
        let configuration = try #require(LeoTreeSitterLanguages.configuration(for: language, fileExtension: nil))
        #expect(configuration.queries[.custom("folds")] != nil)
    }
}
