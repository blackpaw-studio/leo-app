import Foundation

/// A whole-line background a view draws behind a line (a diff's bands).
public enum LeoLineStyle: Hashable, Sendable {
    case added
    case removed
}

/// Line styles for one view: sorted, disjoint runs of lines. A run that
/// overlaps an earlier one is dropped. Runs stay on their text across edits
/// the way hidden ranges do, so a line typed at the end of an added run is
/// added too.
public struct LeoLineStyles: Equatable, Sendable {
    public struct Run: Hashable, Sendable {
        public let lines: Range<Int>
        public let style: LeoLineStyle

        public init(lines: Range<Int>, style: LeoLineStyle) {
            self.lines = lines
            self.style = style
        }
    }

    public static let none = LeoLineStyles()

    public let runs: [Run]

    public init(_ runs: [(lines: Range<Int>, style: LeoLineStyle)] = []) {
        self.init(runs: runs.map { Run(lines: max($0.lines.lowerBound, 0)..<max($0.lines.upperBound, 0), style: $0.style) })
    }

    private init(runs: [Run]) {
        self.runs = runs.filter { !$0.lines.isEmpty }.sorted { $0.lines.lowerBound < $1.lines.lowerBound }.reduce(into: []) { kept, run in
            if let last = kept.last, run.lines.lowerBound < last.lines.upperBound { return }
            kept.append(run)
        }
    }

    public var isEmpty: Bool { runs.isEmpty }

    public func style(ofLine line: Int) -> LeoLineStyle? {
        var low = 0
        var high = runs.count
        while low < high {
            let mid = (low + high) / 2
            if runs[mid].lines.lowerBound <= line { low = mid + 1 } else { high = mid }
        }
        guard low > 0, runs[low - 1].lines.contains(line) else { return nil }
        return runs[low - 1].style
    }

    /// The styles after `edit`, made to the text `lines` indexes.
    public func applying(_ edit: LeoLineEdit, in lines: LeoLineIndex) -> LeoLineStyles {
        guard !isEmpty else { return self }
        let shift = LeoLineShift(edit, in: lines)
        return LeoLineStyles(runs: runs.compactMap { run in shift.range(run.lines).map { Run(lines: $0, style: run.style) } })
    }

    /// The lines styled differently than under `old`, coalesced.
    public func changedLines(from old: LeoLineStyles) -> [Range<Int>] {
        leoCoalesced(Set(runs).symmetricDifference(old.runs).map(\.lines))
    }
}
