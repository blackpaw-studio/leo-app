import Foundation
import Testing

@testable import LeoSyntax

@MainActor
@Suite("LeoTreeSitterDocument symbols")
struct LeoTreeSitterDocumentSymbolsTests {
    private static let source = """
    struct Outer {
        var count = 1
        func method() {
            let inner = 2
        }
    }

    protocol Shape {
        func area() -> Double
    }

    func free() {}
    """

    private func document() throws -> LeoTreeSitterDocument {
        try #require(LeoTreeSitterDocument(
            language: .swift, fileExtension: "swift", content: { Self.source }, onInvalidate: { _ in }))
    }

    @Test("symbols come back with kinds and 0-based lines")
    func kindsAndLines() throws {
        let symbols = try document().symbols()
        func has(_ name: String, _ kind: String, _ line: Int) -> Bool {
            symbols.contains { $0.name == name && $0.kind == kind && $0.line == line }
        }
        #expect(has("Outer", "class", 0))
        #expect(has("count", "property", 1))
        #expect(has("method", "method", 2))
        #expect(has("Shape", "interface", 7))
        #expect(has("area", "method", 8))
        #expect(has("free", "function", 11))
    }

    @Test("a method matched as method and function is listed once, as a method")
    func methodIsNotAlsoAFunction() throws {
        let symbols = try document().symbols()
        #expect(symbols.filter { $0.name == "method" }.map(\.kind) == ["method"])
    }

    @Test("symbols are in source order")
    func sourceOrder() throws {
        let lines = try document().symbols().map(\.line)
        #expect(lines == lines.sorted())
    }

    @Test("enclosing symbols run outermost first")
    func enclosing() throws {
        let offset = (Self.source as NSString).range(of: "let inner").location
        let names = try document().enclosingSymbols(at: offset).map(\.name)
        #expect(names == ["Outer", "method"])
    }

    @Test("outside any declaration there is no enclosing symbol")
    func noEnclosing() throws {
        let offset = (Self.source as NSString).range(of: "\n\nprotocol").location + 1
        #expect(try document().enclosingSymbols(at: offset).isEmpty)
    }

    @Test("a language without a tags query has no symbols")
    func noTagsQuery() throws {
        let json = try #require(LeoTreeSitterDocument(
            language: .json, fileExtension: "json", content: { "{\"a\": 1}" }, onInvalidate: { _ in }))
        #expect(json.symbols().isEmpty)
    }
}
