import Foundation

public struct LeoBlameLine: Sendable, Equatable {
    public let sha: String
    /// 1-based line number in the blamed revision.
    public let finalLine: Int
    public let committerTime: Int
}

public struct LeoBlame: Sendable, Equatable {
    public let lines: [LeoBlameLine]

    /// The commit with the latest committer time; the first such line wins a tie.
    public var newestCommit: String? {
        lines.reduce(nil as LeoBlameLine?) { best, line in
            guard let best else { return line }
            return line.committerTime > best.committerTime ? line : best
        }?.sha
    }
}

/// Parses `git blame --porcelain`. A commit's metadata appears only the first time its sha does.
public enum LeoGitBlameParser {
    public static func parse(_ data: Data) throws -> LeoBlame {
        var times: [String: Int] = [:]
        var lines: [LeoBlameLine] = []
        var pending: (sha: String, finalLine: Int)?

        for raw in data.split(separator: UInt8(ascii: "\n"), omittingEmptySubsequences: false) {
            if raw.first == UInt8(ascii: "\t") {
                // The source line itself, never metadata: it ends the current entry.
                guard let current = pending else { continue }
                guard let time = times[current.sha] else {
                    throw LeoGitParseError.malformed("blame entry for \(current.sha.prefix(8)) has no committer-time")
                }
                lines.append(LeoBlameLine(sha: current.sha, finalLine: current.finalLine, committerTime: time))
                pending = nil
                continue
            }
            let line = String(decoding: raw, as: UTF8.self)
            if let header = entryHeader(line) {
                pending = header
            } else if let pending, line.hasPrefix("committer-time ") {
                times[pending.sha] = Int(line.dropFirst("committer-time ".count))
            }
        }
        return LeoBlame(lines: lines)
    }

    /// `<sha> <original-line> <final-line> [<group-size>]`
    private static func entryHeader(_ line: String) -> (sha: String, finalLine: Int)? {
        let parts = line.split(separator: " ")
        guard parts.count == 3 || parts.count == 4, parts[0].count >= 40, parts[0].allSatisfy(\.isHexDigit),
            Int(parts[1]) != nil, let finalLine = Int(parts[2])
        else { return nil }
        return (String(parts[0]), finalLine)
    }
}
