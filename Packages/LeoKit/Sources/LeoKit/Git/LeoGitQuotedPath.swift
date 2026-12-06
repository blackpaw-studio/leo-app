import Foundation

/// Reverses git's C-style path quoting (`core.quotepath` on or off): `\"`, `\\`, the usual
/// control escapes and three-digit octal bytes.
public enum LeoGitQuotedPath {
    private static let quote = UInt8(ascii: "\"")
    private static let backslash = UInt8(ascii: "\\")

    /// The unquoted text of a string that is entirely one quoted token; nil if it isn't.
    public static func unquote(_ text: String) -> String? {
        let bytes = Array(text.utf8)
        guard let token = scanQuoted(bytes, from: 0), token.end == bytes.count else { return nil }
        return String(decoding: token.decoded, as: UTF8.self)
    }

    /// Reads one quoted token starting at `start` (which must be a `"`). Returns the decoded
    /// bytes and the index just past the closing quote, or nil when the token is malformed.
    static func scanQuoted(_ bytes: [UInt8], from start: Int) -> (decoded: [UInt8], end: Int)? {
        guard start < bytes.count, bytes[start] == quote else { return nil }
        var decoded: [UInt8] = []
        var index = start + 1
        while index < bytes.count {
            let byte = bytes[index]
            index += 1
            if byte == quote { return (decoded, index) }
            guard byte == backslash else {
                decoded.append(byte)
                continue
            }
            guard index < bytes.count else { return nil }
            let escape = bytes[index]
            index += 1
            if let simple = simpleEscapes[escape] {
                decoded.append(simple)
            } else if (UInt8(ascii: "0")...UInt8(ascii: "3")).contains(escape) {
                guard let value = octalByte(first: escape, rest: bytes[index..<min(index + 2, bytes.count)]) else {
                    return nil
                }
                decoded.append(value)
                index += 2
            } else {
                return nil
            }
        }
        return nil  // no closing quote
    }

    private static let simpleEscapes: [UInt8: UInt8] = [
        UInt8(ascii: "a"): 0x07, UInt8(ascii: "b"): 0x08, UInt8(ascii: "f"): 0x0C,
        UInt8(ascii: "n"): 0x0A, UInt8(ascii: "r"): 0x0D, UInt8(ascii: "t"): 0x09,
        UInt8(ascii: "v"): 0x0B, UInt8(ascii: "\""): UInt8(ascii: "\""), UInt8(ascii: "\\"): UInt8(ascii: "\\"),
    ]

    private static func octalByte(first: UInt8, rest: ArraySlice<UInt8>) -> UInt8? {
        guard rest.count == 2 else { return nil }
        var value = Int(first - UInt8(ascii: "0"))
        for digit in rest {
            guard (UInt8(ascii: "0")...UInt8(ascii: "7")).contains(digit) else { return nil }
            value = value * 8 + Int(digit - UInt8(ascii: "0"))
        }
        return UInt8(exactly: value)
    }
}
