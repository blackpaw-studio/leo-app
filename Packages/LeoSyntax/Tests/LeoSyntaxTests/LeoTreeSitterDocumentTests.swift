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

    /// How many times the document read the whole text to follow one edit
    /// and colour the result.
    private func readsForOneEdit(knowingLength: Bool) async throws -> Int {
        var source = "let x = 1\n"
        var reads = 0
        let known: @MainActor () -> Int = { source.utf16.count }
        let document = try #require(LeoTreeSitterDocument(
            language: .swift, fileExtension: "swift", content: { reads += 1; return source },
            length: knowingLength ? known : nil, onInvalidate: { _ in }))
        document.didChange(in: NSRange(location: 0, length: 0), delta: source.utf16.count)
        _ = try await document.highlights(in: NSRange(location: 0, length: source.utf16.count))
        reads = 0

        document.willChange(in: NSRange(location: 3, length: 0))
        source.insert("y", at: source.index(source.startIndex, offsetBy: 3))
        document.didChange(in: NSRange(location: 3, length: 0), delta: 1)
        _ = try await document.highlights(in: NSRange(location: 0, length: source.utf16.count))
        return reads
    }

    @Test("a host that knows the length saves the document a copy of the text per edit")
    func aKnownLengthSavesACopy() async throws {
        let without = try await readsForOneEdit(knowingLength: false)
        let with = try await readsForOneEdit(knowingLength: true)
        #expect(with < without)
    }
}
