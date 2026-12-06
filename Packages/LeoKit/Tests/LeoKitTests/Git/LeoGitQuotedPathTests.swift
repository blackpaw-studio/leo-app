import Testing

@testable import LeoKit

struct LeoGitQuotedPathTests {
    @Test(arguments: [
        (#""plain""#, "plain"),
        (#""a\"b""#, "a\"b"),
        (#""back\\slash""#, "back\\slash"),
        (#""tab\there""#, "tab\there"),
        (#""new\nline""#, "new\nline"),
        (#""cr\rbell\a""#, "cr\rbell\u{7}"),
        (#""\303\274n\303\257""#, "ünï"),
        (#""caf\303\251 and \360\237\230\200""#, "café and 😀"),
    ])
    func unquotesCStyleEscapes(quoted: String, expected: String) {
        #expect(LeoGitQuotedPath.unquote(quoted) == expected)
    }

    @Test(arguments: [#"unquoted"#, #""unterminated"#, #""bad\q""#, #""dangling\""#, #""\9""#, #""\4""#, ""])
    func rejectsMalformedInput(text: String) {
        #expect(LeoGitQuotedPath.unquote(text) == nil)
    }

    @Test func scansOneTokenAndReportsWhereItEnded() throws {
        let bytes = Array(#""a\"b" "b/a\"b""#.utf8)
        let token = try #require(LeoGitQuotedPath.scanQuoted(bytes, from: 0))
        #expect(String(decoding: token.decoded, as: UTF8.self) == "a\"b")
        #expect(token.end == 6)
    }
}
