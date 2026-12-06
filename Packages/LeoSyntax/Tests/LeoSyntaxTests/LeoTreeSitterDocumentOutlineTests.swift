import Foundation
import Testing

@testable import LeoSyntax

/// The outline is parsed once per buffer revision, off the main actor, from a snapshot.
@MainActor
@Suite("LeoTreeSitterDocument outline")
struct LeoTreeSitterDocumentOutlineTests {
    private final class Box { var text = "func one() {}\n" }

    private func document(_ box: Box) throws -> LeoTreeSitterDocument {
        try #require(LeoTreeSitterDocument(
            language: .swift, fileExtension: "swift", content: { box.text }, onInvalidate: { _ in }))
    }

    private func edit(_ document: LeoTreeSitterDocument, _ box: Box, appending suffix: String) {
        let end = (box.text as NSString).length
        document.willChange(in: NSRange(location: end, length: 0))
        box.text += suffix
        document.didChange(in: NSRange(location: end, length: 0), delta: (suffix as NSString).length)
    }

    @Test("asking again with no edit (a caret move) does not parse again")
    func caretMoveDoesNotParse() async throws {
        let box = Box()
        let document = try document(box)
        let first = try #require(await document.outline())
        let second = try #require(await document.outline())
        #expect(first.symbols.map(\.name) == ["one"])
        #expect(second.symbols == first.symbols)
        #expect(document.parseCount == 1)
    }

    @Test("one edit costs one parse, however often the outline is read after it")
    func editParsesOnce() async throws {
        let box = Box()
        let document = try document(box)
        _ = await document.outline()
        edit(document, box, appending: "func two() {}\n")
        let outline = try #require(await document.outline())
        _ = await document.outline()
        #expect(outline.symbols.map(\.name) == ["one", "two"])
        #expect(document.parseCount == 2)
    }

    @Test("concurrent asks for one revision share a parse")
    func concurrentAsksShareAParse() async throws {
        let box = Box()
        let document = try document(box)
        async let a = document.outline()
        async let b = document.outline()
        _ = await (a, b)
        #expect(document.parseCount == 1)
    }

    @Test("a result an edit overtook is discarded, and the next ask parses the new text")
    func staleResultIsDiscarded() async throws {
        let box = Box()
        let document = try document(box)
        document.didSnapshot = { [unowned document] in self.edit(document, box, appending: "func two() {}\n") }
        #expect(await document.outline() == nil)
        document.didSnapshot = nil
        let fresh = try #require(await document.outline())
        #expect(fresh.symbols.map(\.name) == ["one", "two"])
        #expect(document.parseCount == 2)
    }
}
