import Testing

@testable import LeoKit

struct LeoLineEndingsTests {
    @Test func textWithoutANewlineIsLF() {
        #expect(LeoLineEndings.detect("one line") == .lf)
        #expect(LeoLineEndings.detect("") == .lf)
    }

    @Test func allLFIsLF() {
        #expect(LeoLineEndings.detect("a\nb\nc\n") == .lf)
    }

    @Test func allCRLFIsCRLF() {
        #expect(LeoLineEndings.detect("a\r\nb\r\n") == .crlf)
    }

    @Test func aMixOfBothIsMixed() {
        #expect(LeoLineEndings.detect("a\r\nb\nc\r\n") == .mixed)
    }

    @Test func aLoneCRIsNotALineEnding() {
        #expect(LeoLineEndings.detect("a\rb\n") == .lf)
    }

    @Test func labelsAreTheNamesTheStatusBarShows() {
        #expect(LeoLineEndings.Style.lf.label == "LF")
        #expect(LeoLineEndings.Style.crlf.label == "CRLF")
        #expect(LeoLineEndings.Style.mixed.label == "Mixed")
    }
}
