import Foundation

/// Where HEAD points, from `# branch.oid`.
public enum LeoGitHeadOID: Sendable, Equatable {
    /// A repository with no commits yet.
    case initial
    case commit(String)
}

/// Which ref is checked out, from `# branch.head`.
public enum LeoGitHeadRef: Sendable, Equatable {
    case branch(String)
    case detached
}

public struct LeoGitBranchStatus: Sendable, Equatable {
    public var oid: LeoGitHeadOID = .initial
    public var head: LeoGitHeadRef = .detached
    public var upstream: String?
    public var ahead: Int?
    public var behind: Int?
}

public struct LeoGitFileModes: Sendable, Equatable {
    public let head: String
    public let index: String
    public let worktree: String
}

/// The `S<c><m><u>` submodule field; nil on an entry means the path isn't a submodule.
public struct LeoGitSubmoduleState: Sendable, Equatable {
    public let commitChanged: Bool
    public let hasTrackedChanges: Bool
    public let hasUntrackedChanges: Bool
}

public struct LeoGitUnmerged: Sendable, Equatable {
    public let baseMode: String
    public let oursMode: String
    public let theirsMode: String
    public let worktreeMode: String
    public let baseOID: String
    public let oursOID: String
    public let theirsOID: String
}

public struct LeoGitStatusEntry: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case ordinary
        case renamed(from: String, score: Int, isCopy: Bool)
        case unmerged(LeoGitUnmerged)
        case untracked
        case ignored
    }

    public let kind: Kind
    /// Repo-relative, verbatim (never quoted).
    public let path: String
    /// `X` of `XY`: the index state against HEAD ("." when unchanged). "?" or "!" for untracked/ignored.
    public let index: Character
    /// `Y` of `XY`: the worktree state against the index.
    public let worktree: Character
    public let submodule: LeoGitSubmoduleState?
    public let modes: LeoGitFileModes?
    public let headOID: String?
    public let indexOID: String?
    /// True when `path` (or a rename's original) isn't valid UTF-8 and was decoded lossily, so
    /// it shows as U+FFFD but names a different file than any UTF-8 name with that text. It can
    /// be shown but must not be opened, staged, discarded or rewritten.
    public var pathIsLossy = false
}

public struct LeoGitStatus: Sendable, Equatable {
    public var branch: LeoGitBranchStatus
    public var entries: [LeoGitStatusEntry]
}

/// Parses `git status --porcelain=v2 -z --branch`.
public enum LeoGitStatusParser {
    public static func parse(_ data: Data) throws -> LeoGitStatus {
        let records = data.split(separator: 0, omittingEmptySubsequences: true).map { LeoGitPathText.decode($0) }
        var status = LeoGitStatus(branch: LeoGitBranchStatus(), entries: [])
        var index = 0
        while index < records.count {
            let (record, isLossy) = records[index]
            index += 1
            if record.hasPrefix("# ") {
                try parseHeader(record, into: &status.branch)
                continue
            }
            switch record.first {
            case "1": status.entries.append(try ordinary(record).flagged(isLossy))
            case "2":
                guard index < records.count else { throw LeoGitParseError.truncated("rename entry without original path") }
                let (original, originalIsLossy) = records[index]
                status.entries.append(try renamed(record, original: original).flagged(isLossy || originalIsLossy))
                index += 1
            case "u": status.entries.append(try unmerged(record).flagged(isLossy))
            case "?": status.entries.append(try plain(record, kind: .untracked, marker: "?").flagged(isLossy))
            case "!": status.entries.append(try plain(record, kind: .ignored, marker: "!").flagged(isLossy))
            default: throw LeoGitParseError.malformed("unknown status record: \(record.prefix(40))")
            }
        }
        return status
    }

    private static func parseHeader(_ record: String, into branch: inout LeoGitBranchStatus) throws {
        let parts = record.dropFirst(2).split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { return }
        let value = String(parts[1])
        switch parts[0] {
        case "branch.oid": branch.oid = value == "(initial)" ? .initial : .commit(value)
        case "branch.head": branch.head = value == "(detached)" ? .detached : .branch(value)
        case "branch.upstream": branch.upstream = value
        case "branch.ab":
            let counts = value.split(separator: " ")
            guard counts.count == 2, let ahead = Int(counts[0].dropFirst()), let behind = Int(counts[1].dropFirst()) else {
                throw LeoGitParseError.malformed("branch.ab: \(value)")
            }
            branch.ahead = ahead
            branch.behind = behind
        default: break  // branch.* headers added by newer git are ignored
        }
    }

    private static func fields(_ record: String, count: Int) throws -> [String] {
        let parts = record.split(separator: " ", maxSplits: count - 1, omittingEmptySubsequences: false).map(String.init)
        guard parts.count == count, !parts[count - 1].isEmpty else {
            throw LeoGitParseError.malformed("expected \(count) fields: \(record.prefix(40))")
        }
        return parts
    }

    private static func xy(_ field: String) throws -> (Character, Character) {
        guard field.count == 2, let x = field.first, let y = field.last else {
            throw LeoGitParseError.malformed("bad XY field: \(field)")
        }
        return (x, y)
    }

    private static func submodule(_ field: String) throws -> LeoGitSubmoduleState? {
        let chars = Array(field)
        guard chars.count == 4 else { throw LeoGitParseError.malformed("bad submodule field: \(field)") }
        guard chars[0] == "S" else { return nil }
        return LeoGitSubmoduleState(
            commitChanged: chars[1] == "C", hasTrackedChanges: chars[2] == "M", hasUntrackedChanges: chars[3] == "U")
    }

    private static func ordinary(_ record: String) throws -> LeoGitStatusEntry {
        let f = try fields(record, count: 9)
        let (x, y) = try xy(f[1])
        return LeoGitStatusEntry(
            kind: .ordinary, path: f[8], index: x, worktree: y, submodule: try submodule(f[2]),
            modes: LeoGitFileModes(head: f[3], index: f[4], worktree: f[5]), headOID: f[6], indexOID: f[7])
    }

    private static func renamed(_ record: String, original: String) throws -> LeoGitStatusEntry {
        let f = try fields(record, count: 10)
        let (x, y) = try xy(f[1])
        let score = f[8]
        guard let kind = score.first, kind == "R" || kind == "C", let percent = Int(score.dropFirst()) else {
            throw LeoGitParseError.malformed("bad rename score: \(score)")
        }
        return LeoGitStatusEntry(
            kind: .renamed(from: original, score: percent, isCopy: kind == "C"), path: f[9], index: x, worktree: y,
            submodule: try submodule(f[2]), modes: LeoGitFileModes(head: f[3], index: f[4], worktree: f[5]),
            headOID: f[6], indexOID: f[7])
    }

    private static func unmerged(_ record: String) throws -> LeoGitStatusEntry {
        let f = try fields(record, count: 11)
        let (x, y) = try xy(f[1])
        let info = LeoGitUnmerged(
            baseMode: f[3], oursMode: f[4], theirsMode: f[5], worktreeMode: f[6],
            baseOID: f[7], oursOID: f[8], theirsOID: f[9])
        return LeoGitStatusEntry(
            kind: .unmerged(info), path: f[10], index: x, worktree: y, submodule: try submodule(f[2]),
            modes: nil, headOID: nil, indexOID: nil)
    }

    private static func plain(_ record: String, kind: LeoGitStatusEntry.Kind, marker: Character) throws -> LeoGitStatusEntry {
        let path = String(record.dropFirst(2))
        guard !path.isEmpty else { throw LeoGitParseError.malformed("\(marker) record without a path") }
        return LeoGitStatusEntry(
            kind: kind, path: path, index: marker, worktree: marker, submodule: nil, modes: nil, headOID: nil, indexOID: nil)
    }
}

extension LeoGitStatusEntry {
    fileprivate func flagged(_ isLossy: Bool) -> LeoGitStatusEntry {
        var copy = self
        copy.pathIsLossy = isLossy
        return copy
    }
}
