import Foundation

/// Lines an agent changed, kept in step with the buffer's later edits.
public struct LeoLineAnnotations: Equatable, Sendable {
    public struct Range: Equatable, Sendable {
        public let lines: Swift.Range<Int>
        public let agent: String
        public let timestamp: Date

        public init(lines: Swift.Range<Int>, agent: String, timestamp: Date) {
            self.lines = lines
            self.agent = agent
            self.timestamp = timestamp
        }
    }

    public let ranges: [Range]

    public init(ranges: [Range] = []) { self.ranges = ranges }

    /// The annotations after `edit`, made against `lines` (the text before
    /// it): ranges move with the lines they cover, and any range the edit
    /// touches is dropped, since its lines are no longer the agent's.
    public func applying(_ edit: LeoLineEdit, in lines: LeoLineIndex) -> LeoLineAnnotations {
        let shift = LeoLineShift(edit, in: lines)
        return LeoLineAnnotations(ranges: ranges.compactMap { range in
            guard !shift.touches(range.lines), let moved = shift.range(range.lines) else { return nil }
            return Range(lines: moved, agent: range.agent, timestamp: range.timestamp)
        })
    }
}
