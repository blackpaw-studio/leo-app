import Foundation

public struct LeoNumstatRow: Sendable, Equatable {
    public let path: String
    /// The source path of a rename.
    public let oldPath: String?
    /// nil for a binary file.
    public let added: Int?
    public let deleted: Int?
}

public struct LeoNumstatTotals: Sendable, Equatable {
    public let added: Int
    public let deleted: Int
    public let files: Int
}

/// Parses `git diff --numstat -z`: `added<TAB>deleted<TAB>path<NUL>`, and for renames
/// `added<TAB>deleted<TAB><NUL>old<NUL>new<NUL>`. Binary files report `-`.
public enum LeoGitNumstatParser {
    public static func parse(_ data: Data) throws -> [LeoNumstatRow] {
        // Paths are never empty, so empty records (the trailing NUL) can be dropped.
        let records = data.split(separator: 0, omittingEmptySubsequences: true)
            .map { String(decoding: $0, as: UTF8.self) }
        var rows: [LeoNumstatRow] = []
        var index = 0
        while index < records.count {
            let record = records[index]
            index += 1
            let parts = record.split(separator: "\t", maxSplits: 2, omittingEmptySubsequences: false)
            guard parts.count == 3, let added = count(parts[0]), let deleted = count(parts[1]) else {
                throw LeoGitParseError.malformed("numstat record: \(record.prefix(40))")
            }
            if parts[2].isEmpty {
                guard index + 1 < records.count else { throw LeoGitParseError.truncated("rename numstat without both paths") }
                rows.append(LeoNumstatRow(path: records[index + 1], oldPath: records[index], added: added.value, deleted: deleted.value))
                index += 2
            } else {
                rows.append(LeoNumstatRow(path: String(parts[2]), oldPath: nil, added: added.value, deleted: deleted.value))
            }
        }
        return rows
    }

    /// Summed counts; binary files count as files but add no lines.
    public static func totals(_ rows: [LeoNumstatRow]) -> LeoNumstatTotals {
        LeoNumstatTotals(
            added: rows.reduce(0) { $0 + ($1.added ?? 0) }, deleted: rows.reduce(0) { $0 + ($1.deleted ?? 0) },
            files: rows.count)
    }

    /// `Optional<Int?>`: nil = not a count at all, `.some(nil)` = the binary marker.
    private static func count(_ field: Substring) -> (value: Int?, Void)? {
        if field == "-" { return (nil, ()) }
        guard let number = Int(field), number >= 0 else { return nil }
        return (number, ())
    }
}
