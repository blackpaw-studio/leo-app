import Foundation

public struct LeoGitCommit: Sendable, Equatable {
    public let sha: String
    public let shortSha: String
    public let author: String
    public let authorTime: Date
    public let subject: String
}

/// Parses `git log -z --format=%H%x00%h%x00%an%x00%at%x00%s%x00`: five NUL-terminated fields,
/// then the empty record `-z` adds as the commit terminator.
public enum LeoGitLogParser {
    /// The format string `LeoGitCommand.log` passes; kept here so builder and parser agree.
    public static let format = "%H%x00%h%x00%an%x00%at%x00%s%x00"

    private static let fieldCount = 5

    public static func parse(_ data: Data) throws -> [LeoGitCommit] {
        let records = data.split(separator: 0, omittingEmptySubsequences: false)
            .map { String(decoding: $0, as: UTF8.self) }
        var commits: [LeoGitCommit] = []
        var index = 0
        while index < records.count {
            if index == records.count - 1, records[index].isEmpty { break }  // after the final terminator
            guard index + fieldCount < records.count else {
                throw LeoGitParseError.truncated("log record has fewer than \(fieldCount) fields")
            }
            let fields = records[index..<index + fieldCount]
            guard let seconds = TimeInterval(fields[index + 3]) else {
                throw LeoGitParseError.malformed("log author time: \(fields[index + 3])")
            }
            guard records[index + fieldCount].isEmpty else {
                throw LeoGitParseError.malformed("log record is missing its terminator")
            }
            commits.append(
                LeoGitCommit(
                    sha: fields[index], shortSha: fields[index + 1], author: fields[index + 2],
                    authorTime: Date(timeIntervalSince1970: seconds), subject: fields[index + 4]))
            index += fieldCount + 1
        }
        return commits
    }
}
