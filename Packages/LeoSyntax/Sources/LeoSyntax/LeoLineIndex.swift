import Foundation
import SwiftTreeSitter

/// Where each line of one text snapshot starts (UTF-16 offsets), for turning a viewport's lines
/// into the range to query and a fold's last line into its text. Built off the main actor.
struct LeoLineIndex: @unchecked Sendable {
    let text: NSString
    let starts: [Int]

    /// nil when the task building it was cancelled (a newer revision replaced the snapshot).
    init?(_ source: String) {
        var starts = [0]
        var offset = 0
        for unit in source.utf16 {
            offset += 1
            if unit == 10 { starts.append(offset) }
            if offset & 0xFFFF == 0, Task.isCancelled { return nil }
        }
        self.text = source as NSString
        self.starts = starts
    }

    /// The text of `lines`; nil when they lie wholly past the end.
    func utf16Range(ofLines lines: Range<Int>) -> NSRange? {
        guard lines.lowerBound < starts.count, !lines.isEmpty else { return nil }
        let start = starts[max(0, lines.lowerBound)]
        let end = lines.upperBound < starts.count ? starts[lines.upperBound] : text.length
        return NSRange(location: start, length: end - start)
    }

    func trimmedText(ofLine line: Int) -> String {
        guard line >= 0, line < starts.count else { return "" }
        let end = line + 1 < starts.count ? starts[line + 1] : text.length
        return text.substring(with: NSRange(location: starts[line], length: end - starts[line]))
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// The fold captures in `named` as ranges: one per header line (the longest), in line order.
    func foldRanges(from named: [NamedRange]) -> [LeoTreeSitterDocument.FoldRange] {
        var longest: [Int: (end: Int, isIndentation: Bool)] = [:]
        for capture in named where capture.nameComponents.first == "fold" {
            let points = capture.tsRange.points
            let start = Int(points.lowerBound.row)
            // A node that swallows its trailing newline ends at column 0 of the next line.
            let end = Int(points.upperBound.row) - (points.upperBound.column == 0 ? 1 : 0)
            guard end > start, end > (longest[start]?.end ?? start) else { continue }
            longest[start] = (end, capture.nameComponents.count > 1)
        }
        return longest.keys.sorted().compactMap { start in
            guard let (end, isIndentation) = longest[start], end < starts.count else { return nil }
            return .init(startLine: start, endLine: end, closingLineText: isIndentation ? "" : trimmedText(ofLine: end))
        }
    }
}
