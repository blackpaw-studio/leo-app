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
    /// The anchored line's text. A comment is on one line, never a range.
    public var lineText: String
    /// Up to two lines before the anchor, nearest last.
    public var contextBefore: [String]
    /// Up to two lines after the anchor, nearest first.
    public var contextAfter: [String]
    public var body: String
    /// A comment saved before drafts existed has no state: it was added to the review, so it is `pending`.
    public var state: State
    /// The words in an open Edit box while this comment is being reworded; nil when no box is open on
    /// it. The box's text is saved with the comment, so another window and a relaunch see it too.
    public var pendingBody: String?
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
        state: State = .pending,
        pendingBody: String? = nil,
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
        self.pendingBody = pendingBody
        self.createdAt = createdAt
        self.isOutdated = isOutdated
    }

    private enum CodingKeys: String, CodingKey {
        case id, path, side, line, lineText, contextBefore, contextAfter, body, state, pendingBody, createdAt, isOutdated
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(UUID.self, forKey: .id)
        path = try container.decode(String.self, forKey: .path)
        side = try container.decode(Side.self, forKey: .side)
        line = try container.decode(Int.self, forKey: .line)
        lineText = try container.decode(String.self, forKey: .lineText)
        contextBefore = try container.decode([String].self, forKey: .contextBefore)
        contextAfter = try container.decode([String].self, forKey: .contextAfter)
        body = try container.decode(String.self, forKey: .body)
        state = try container.decodeIfPresent(State.self, forKey: .state) ?? .pending
        pendingBody = try container.decodeIfPresent(String.self, forKey: .pendingBody)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
        isOutdated = try container.decode(Bool.self, forKey: .isOutdated)
    }
}
