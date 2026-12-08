import Foundation

/// A point in the text as the user counts it: a logical line and a visual
/// column (a tab advances to the next tab stop; every other character is one).
/// Wide East Asian characters count as one column, which is exact in the
/// editor's monospaced Latin text and off by one per wide character beside CJK.
public struct LeoColumnPoint: Equatable, Sendable {
    public var line: Int
    public var column: Int

    public init(line: Int, column: Int) {
        self.line = line
        self.column = column
    }
}

/// Maps between UTF-16 offsets on one line and visual columns.
public enum LeoVisualColumns {
    static func width(of unit: unichar, atColumn column: Int, tabWidth: Int) -> Int {
        guard unit == 0x09 else { return 1 }
        let stop = max(tabWidth, 1)
        return stop - column % stop
    }

    /// The visual column of `offset`, counting from `lineStart`.
    public static func column(of offset: Int, lineStart: Int, in text: NSString, tabWidth: Int) -> Int {
        var column = 0
        var position = lineStart
        while position < offset {
            let next = NSMaxRange(text.rangeOfComposedCharacterSequence(at: position))
            column += width(of: text.character(at: position), atColumn: column, tabWidth: tabWidth)
            position = next
        }
        return column
    }

    /// The offset on `content` nearest to visual `column`: a column inside a
    /// tab rounds to the nearer side (halfway goes after), and a column past
    /// the end of a short line gives its end.
    static func offset(forColumn target: Int, in content: NSRange, text: NSString, tabWidth: Int) -> Int {
        var column = 0
        var position = content.location
        while position < NSMaxRange(content) {
            if column >= target { return position }
            let next = min(NSMaxRange(text.rangeOfComposedCharacterSequence(at: position)), NSMaxRange(content))
            let advance = width(of: text.character(at: position), atColumn: column, tabWidth: tabWidth)
            if column + advance > target { return target - column < column + advance - target ? position : next }
            column += advance
            position = next
        }
        return NSMaxRange(content)
    }
}

extension LeoLineIndex {
    /// The line's text range without its terminator (LF, or CRLF).
    func contentRange(ofLine line: Int, in text: NSString) -> NSRange? {
        guard let range = self.range(ofLine: line) else { return nil }
        var end = range.upperBound
        if end > range.lowerBound, text.character(at: end - 1) == 0x0A {
            end -= 1
            if end > range.lowerBound, text.character(at: end - 1) == 0x0D { end -= 1 }
        }
        return NSRange(location: range.lowerBound, length: end - range.lowerBound)
    }
}
