import Testing

@testable import Ghostty

/// A hunk header names the declaration on one short line, whatever the source line looks like.
@MainActor
struct LeoDiffSymbolsSignatureTests {
    @Test func aVeryLongLineIsCutBeforeItIsCollapsed() {
        let minified = "func " + String(repeating: "x", count: 5_000) + "(_ a: Int) {"

        let signature = LeoDiffSymbols.signature(ofLine: minified)

        #expect(signature.count <= LeoDiffSymbols.maxSignatureLength)
        #expect(signature.hasPrefix("func xxx"))
    }

    @Test func whitespaceCollapsesWithinTheCut() {
        let padded = String(repeating: " ", count: 150) + "func  a(\t_ b: Int) {"
        #expect(LeoDiffSymbols.signature(ofLine: padded) == "func a(_ b: Int)", "indentation isn't spent on the cut")
    }

    @Test func anAttributeOrCommentLineIsDecorationButADeclarationThatStartsWithOneIsNot() {
        #expect(LeoDiffSymbols.isDecorationOnly("    @discardableResult\n"), "a line as the buffer hands it over, newline and all")
        #expect(LeoDiffSymbols.isDecorationOnly("    @discardableResult"))
        #expect(LeoDiffSymbols.isDecorationOnly("  @available(macOS 14, *)"))
        #expect(LeoDiffSymbols.isDecorationOnly("/// Closes a tab."))
        #expect(!LeoDiffSymbols.isDecorationOnly("@MainActor final class Tabs {"))
        #expect(!LeoDiffSymbols.isDecorationOnly("    func close(_ id: Int) {"))
    }
}
