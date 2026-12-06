import Foundation
import Testing

@testable import LeoSyntax

@MainActor
@Suite("LeoTreeSitterDocument")
struct LeoTreeSitterDocumentTests {
    @Test("a Swift keyword and string come back as tokens")
    func swiftHighlights() async throws {
        let source = "let name = \"leo\"\n"
        let document = try #require(LeoTreeSitterDocument(
            language: .swift, fileExtension: "swift", content: { source }, onInvalidate: { _ in }))
        document.didChange(in: NSRange(location: 0, length: 0), delta: source.utf16.count)

        let highlights = try await document.highlights(in: NSRange(location: 0, length: source.utf16.count))

        let tokens = highlights.compactMap { highlight in highlight.token.map { (($0), (source as NSString).substring(with: highlight.range)) } }
        #expect(tokens.contains { $0.0 == .keyword && $0.1 == "let" })
        #expect(tokens.contains { $0.0 == .string && $0.1.contains("leo") })
    }

    /// What a painter that lets the later highlight win shows at `offset`.
    private func colour(at offset: Int, in highlights: [LeoTreeSitterDocument.Highlight]) -> LeoSyntaxToken?? {
        highlights.last { NSLocationInRange(offset, $0.range) }.map(\.token)
    }

    @Test("a @spell capture after @comment leaves the comment coloured")
    func spellDoesNotResetAComment() async throws {
        let source = "let x = 1 // note\n"
        let document = try #require(LeoTreeSitterDocument(
            language: .swift, fileExtension: "swift", content: { source }, onInvalidate: { _ in }))
        document.didChange(in: NSRange(location: 0, length: 0), delta: source.utf16.count)

        let highlights = try await document.highlights(in: NSRange(location: 0, length: source.utf16.count))

        #expect(colour(at: 11, in: highlights) == .some(.comment))
    }
}
