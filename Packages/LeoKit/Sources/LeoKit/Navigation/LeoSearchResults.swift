import Foundation

/// One matching line. `ranges` are UTF-16 offsets into `lineText`, ready for NSRange.
public struct LeoSearchMatch: Sendable, Equatable {
    public let line: Int
    public let ranges: [Range<Int>]
    /// The line without its line ending.
    public let lineText: String
}

public struct LeoSearchFileResult: Sendable, Equatable {
    /// Relative to the searched folder, verbatim.
    public let path: String
    /// True when the file name isn't valid UTF-8 and `path` had to be decoded lossily: it can
    /// be shown but must not be opened or rewritten.
    public let pathIsLossy: Bool
    public let matches: [LeoSearchMatch]

    public init(path: String, pathIsLossy: Bool = false, matches: [LeoSearchMatch]) {
        self.path = path
        self.pathIsLossy = pathIsLossy
        self.matches = matches
    }
}

enum LeoSearchText {
    /// A line's text without its trailing `\n` or `\r\n`.
    static func strippingLineEnding(_ text: String) -> String {
        var text = Substring(text)
        if text.last == "\n" { text.removeLast() }
        if text.last == "\r" { text.removeLast() }
        return String(text)
    }

    /// The UTF-16 offset of the byte at `byteOffset` in `bytes`, decoding lossily.
    static func utf16Offset(ofByte byteOffset: Int, in bytes: [UInt8]) -> Int {
        let clamped = max(0, min(byteOffset, bytes.count))
        return String(decoding: bytes[..<clamped], as: UTF8.self).utf16.count
    }
}
