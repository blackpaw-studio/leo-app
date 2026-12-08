import Foundation

/// One matching line. `ranges` are UTF-16 offsets into `lineText`, ready for NSRange.
public struct LeoSearchMatch: Sendable, Equatable {
    public let line: Int
    /// Highlight ranges, capped per line for display; may hold fewer than `occurrences`.
    public let ranges: [Range<Int>]
    /// The line without its line ending.
    public let lineText: String
    /// Every match on the line, uncapped: the figure all totals and Replace labels sum.
    public let occurrences: Int

    /// `occurrences` defaults to the kept ranges, at least 1 (a listed line holds a match).
    public init(line: Int, ranges: [Range<Int>], lineText: String, occurrences: Int? = nil) {
        self.line = line
        self.ranges = ranges
        self.lineText = lineText
        self.occurrences = max(occurrences ?? ranges.count, 1)
    }
}

public struct LeoSearchFileResult: Sendable, Equatable {
    /// Relative to the searched folder, verbatim.
    public let path: String
    /// True when the file name isn't valid UTF-8 and `path` had to be decoded lossily: it can
    /// be shown but must not be opened or rewritten.
    public let pathIsLossy: Bool
    public let matches: [LeoSearchMatch]
    /// Occurrences in the file, summed over its rows.
    public var occurrences: Int { matches.reduce(0) { $0 + $1.occurrences } }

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

    /// The UTF-16 offset of each byte offset in `byteOffsets` within `bytes`, decoding lossily
    /// (as `utf16Offset(ofByte:in:)` would, one at a time), in one pass over `bytes`. Offsets past
    /// the end clamp to it.
    static func utf16Offsets(ofBytes byteOffsets: [Int], in bytes: [UInt8]) -> [Int: Int] {
        var wanted = Set(byteOffsets).sorted()[...]
        var result: [Int: Int] = [:]
        var parser = Unicode.UTF8.ForwardParser()
        var iterator = bytes.makeIterator()
        var byte = 0
        var units = 0
        while !wanted.isEmpty {
            let step: (bytes: Int, units: Int)
            switch parser.parseScalar(from: &iterator) {
            case .valid(let encoded): step = (encoded.count, UTF8.decode(encoded).utf16.count)
            case .error(let length): step = (length, 1)  // one U+FFFD
            case .emptyInput: step = (0, 0)
            }
            let atEnd = step.bytes == 0
            // Offsets before this scalar's end: at its start, or inside it (a prefix cut there
            // ends in one U+FFFD). At the end of input, everything left clamps there.
            while let offset = wanted.first, atEnd || offset < byte + step.bytes {
                result[offset] = atEnd || offset <= byte ? units : units + 1
                wanted.removeFirst()
            }
            byte += step.bytes
            units += step.units
        }
        return result
    }

    /// The UTF-16 offset of the byte at `byteOffset` in `bytes`, decoding lossily.
    static func utf16Offset(ofByte byteOffset: Int, in bytes: [UInt8]) -> Int {
        let clamped = max(0, min(byteOffset, bytes.count))
        return String(lossyUTF8: bytes[..<clamped]).utf16.count
    }
}
