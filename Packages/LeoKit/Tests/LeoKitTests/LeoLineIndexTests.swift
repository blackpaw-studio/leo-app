import Testing

@testable import LeoKit

struct LeoLineIndexTests {
    @Test("empty text is one empty line")
    func emptyText() {
        let index = LeoLineIndex("")
        #expect(index.lineCount == 1)
        #expect(index.range(ofLine: 0) == 0..<0)
        #expect(index.line(at: 0) == 0)
    }

    @Test("a trailing newline opens a final empty line")
    func trailingNewline() {
        let index = LeoLineIndex("a\nb\n")
        #expect(index.lineCount == 3)
        #expect(index.range(ofLine: 1) == 2..<4)
        #expect(index.range(ofLine: 2) == 4..<4)
        #expect(index.line(at: 4) == 2)
    }

    @Test("CRLF is one terminator and a lone CR is not a break")
    func crlf() {
        let index = LeoLineIndex("a\r\nb\rc\r\n")
        #expect(index.lineCount == 3)
        #expect(index.range(ofLine: 0) == 0..<3)
        #expect(index.range(ofLine: 1) == 3..<8)
        #expect(index.line(at: 2) == 0)  // between CR and LF is still line 0
    }

    @Test("offsets count UTF-16 units")
    func utf16Offsets() {
        let index = LeoLineIndex("😀\nx")
        #expect(index.range(ofLine: 0) == 0..<3)
        #expect(index.line(at: 3) == 1)
    }

    @Test("out-of-range offsets and lines clamp or return nil")
    func clamping() {
        let index = LeoLineIndex("a\nb")
        #expect(index.line(at: 99) == 1)
        #expect(index.line(at: -5) == 0)
        #expect(index.range(ofLine: 2) == nil)
        #expect(index.range(ofLine: -1) == nil)
    }

    @Test("an edit spanning lines matches a rebuild")
    func editSpanningLines() {
        let before = "one\ntwo\nthree\nfour"
        let edit = LeoLineEdit(range: 2..<10, replacement: "X\nY\nZ\n")
        expectEditMatchesRebuild(before, edit)
    }

    @Test("an edit at the end of the document matches a rebuild")
    func editAtEnd() {
        expectEditMatchesRebuild("a\nb", LeoLineEdit(range: 3..<3, replacement: "\nc\n"))
        expectEditMatchesRebuild("a\nb\n", LeoLineEdit(range: 4..<4, replacement: "z"))
    }

    @Test("deleting a newline joins lines; splitting a CRLF stays consistent")
    func joinAndSplit() {
        expectEditMatchesRebuild("a\nb\nc", LeoLineEdit(range: 1..<2, replacement: ""))
        expectEditMatchesRebuild("a\r\nb", LeoLineEdit(range: 2..<2, replacement: "\n"))
        expectEditMatchesRebuild("a\r\nb", LeoLineEdit(range: 1..<2, replacement: ""))
    }

    private func expectEditMatchesRebuild(_ text: String, _ edit: LeoLineEdit) {
        let utf16 = Array(text.utf16)
        let after = String(decoding: utf16[..<edit.range.lowerBound], as: UTF16.self)
            + edit.replacement
            + String(decoding: utf16[edit.range.upperBound...], as: UTF16.self)
        #expect(LeoLineIndex(text).applying(edit) == LeoLineIndex(after))
    }
}
