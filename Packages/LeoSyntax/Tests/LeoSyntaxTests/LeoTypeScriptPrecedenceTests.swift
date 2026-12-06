import Foundation
import Testing

@testable import LeoSyntax

@MainActor
@Suite("TypeScript query precedence")
struct LeoTypeScriptPrecedenceTests {
    /// What a painter that lets the later highlight win shows at `offset`.
    private func colour(at offset: Int, in highlights: [LeoTreeSitterDocument.Highlight]) -> LeoSyntaxToken?? {
        highlights.last { NSLocationInRange(offset, $0.range) }.map(\.token)
    }

    @Test("a TypeScript-only pattern wins over the JavaScript one on the same node")
    func typeScriptPatternsWin() async throws {
        let source = "function f(): void {}\n"
        let document = try #require(LeoTreeSitterDocument(
            language: .typescript, fileExtension: "ts", content: { source }, onInvalidate: { _ in }))
        document.didChange(in: NSRange(location: 0, length: 0), delta: source.utf16.count)

        let highlights = try await document.highlights(in: NSRange(location: 0, length: source.utf16.count))

        // JavaScript's query calls `void` a keyword; TypeScript's calls this one a type.
        #expect(colour(at: 15, in: highlights) == .some(.type))
    }
}
