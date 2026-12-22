import Foundation

/// One recorded turn of an agent: the two snapshot commits around it and what
/// the daemon says may be done with it (`turn_snapshots`).
public struct LeoTurnSnapshot: Decodable, Equatable, Sendable, Identifiable {
    /// How the turn ended. Open-ended, so a newer daemon's value still decodes.
    public struct Outcome: RawRepresentable, Hashable, Sendable {
        public let rawValue: String
        public init(rawValue: String) { self.rawValue = rawValue }
        public static let completed = Outcome(rawValue: "completed")
        public static let interrupted = Outcome(rawValue: "interrupted")
        public static let failed = Outcome(rawValue: "failed")
    }

    public let seq: Int
    public let promptPreview: String
    public let startedAt: Date?
    public let endedAt: Date?
    public let outcome: Outcome
    public let filesChanged: Int
    public let additions: Int
    public let deletions: Int
    public let undoable: Bool
    public let undone: Bool
    public let redoable: Bool
    /// Another agent or a non-isolated dispatch was active in the workspace.
    public let shared: Bool
    public let baselineCommit: String
    /// Nil while the turn is still running.
    public let endCommit: String?

    public var id: Int { seq }
    public var isRunning: Bool { endCommit == nil }

    public init(
        seq: Int, promptPreview: String = "", startedAt: Date? = nil, endedAt: Date? = nil,
        outcome: Outcome = .completed, filesChanged: Int = 0, additions: Int = 0, deletions: Int = 0,
        undoable: Bool = false, undone: Bool = false, redoable: Bool = false, shared: Bool = false,
        baselineCommit: String, endCommit: String?
    ) {
        self.seq = seq
        self.promptPreview = promptPreview
        self.startedAt = startedAt
        self.endedAt = endedAt
        self.outcome = outcome
        self.filesChanged = filesChanged
        self.additions = additions
        self.deletions = deletions
        self.undoable = undoable
        self.undone = undone
        self.redoable = redoable
        self.shared = shared
        self.baselineCommit = baselineCommit
        self.endCommit = endCommit
    }

    private enum CodingKeys: String, CodingKey {
        case seq, outcome, additions, deletions, undoable, undone, redoable, shared
        case promptPreview = "prompt_preview"
        case startedAt = "started_at"
        case endedAt = "ended_at"
        case filesChanged = "files_changed"
        case baselineCommit = "baseline_commit"
        case endCommit = "end_commit"
    }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        func date(_ key: CodingKeys) -> Date? { (try? values.decodeIfPresent(LeoChatTimestamp.self, forKey: key))?.date }
        func count(_ key: CodingKeys) throws -> Int { try values.decodeIfPresent(Int.self, forKey: key) ?? 0 }
        func flag(_ key: CodingKeys) throws -> Bool { try values.decodeIfPresent(Bool.self, forKey: key) ?? false }
        let end = try values.decodeIfPresent(String.self, forKey: .endCommit)
        self.init(
            seq: try values.decode(Int.self, forKey: .seq),
            promptPreview: try values.decodeIfPresent(String.self, forKey: .promptPreview) ?? "",
            startedAt: date(.startedAt), endedAt: date(.endedAt),
            outcome: Outcome(rawValue: try values.decodeIfPresent(String.self, forKey: .outcome) ?? ""),
            filesChanged: try count(.filesChanged), additions: try count(.additions), deletions: try count(.deletions),
            undoable: try flag(.undoable), undone: try flag(.undone), redoable: try flag(.redoable),
            shared: try flag(.shared),
            baselineCommit: try values.decode(String.self, forKey: .baselineCommit),
            endCommit: end?.isEmpty == false ? end : nil
        )
    }
}

/// An agent's recent turns, newest first.
public struct LeoTurnList: Decodable, Equatable, Sendable {
    public let supported: Bool
    /// Why not, when unsupported: `not_git`, `no_commits`, `harness`, `disabled`.
    public let reason: String?
    /// The git toplevel the turns' paths are relative to; nil when unsaid.
    public let root: String?
    public let turns: [LeoTurnSnapshot]

    public init(supported: Bool, reason: String? = nil, root: String? = nil, turns: [LeoTurnSnapshot] = []) {
        self.supported = supported
        self.reason = reason
        self.root = root
        self.turns = turns
    }

    private enum CodingKeys: String, CodingKey { case supported, reason, root, turns }

    public init(from decoder: any Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        let root = try values.decodeIfPresent(String.self, forKey: .root)
        self.init(
            supported: try values.decode(Bool.self, forKey: .supported),
            reason: try values.decodeIfPresent(String.self, forKey: .reason),
            root: root?.isEmpty == false ? root : nil,
            turns: try values.decodeIfPresent([LeoTurnSnapshot].self, forKey: .turns) ?? []
        )
    }

    public func turn(seq: Int) -> LeoTurnSnapshot? { turns.first { $0.seq == seq } }
}
