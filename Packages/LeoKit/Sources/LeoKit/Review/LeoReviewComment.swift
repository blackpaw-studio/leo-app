import Foundation

/// A line comment on a review. The anchored line's text and context travel with it so it can be
/// re-found after the diff changes (`LeoReviewAnchor`) and quoted in the sent message.
public struct LeoReviewComment: Sendable, Equatable, Codable, Identifiable {
    public enum Side: String, Sendable, Codable { case old, new }
    public enum State: String, Sendable, Codable { case draft, pending }

    public let id: UUID
    public var path: String
    public var side: Side
    public var line: Int
    /// The anchored line's text. Several lines (joined with `\n`) when a comment spans a range.
    public var lineText: String
    /// Up to two lines before the anchor, nearest last.
    public var contextBefore: [String]
    /// Up to two lines after the anchor, nearest first.
    public var contextAfter: [String]
    public var body: String
    public var state: State
    public let createdAt: Date
    /// Set when the anchor could not be re-found; the comment is kept and still sent.
    public var isOutdated: Bool

    public init(
        id: UUID = UUID(),
        path: String,
        side: Side,
        line: Int,
        lineText: String,
        contextBefore: [String] = [],
        contextAfter: [String] = [],
        body: String,
        state: State = .draft,
        createdAt: Date = Date(),
        isOutdated: Bool = false
    ) {
        self.id = id
        self.path = path
        self.side = side
        self.line = line
        self.lineText = lineText
        self.contextBefore = contextBefore
        self.contextAfter = contextAfter
        self.body = body
        self.state = state
        self.createdAt = createdAt
        self.isOutdated = isOutdated
    }
}
