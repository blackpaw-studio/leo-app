import Foundation

public enum LeoReviewMessageResult: Sendable, Equatable {
    case ok(String)
    /// The comments alone exceed `LeoReviewMessage.limitBytes`; the user must shorten or send in parts.
    case tooLong
}

/// Formats review comments into the message sent to the agent.
public enum LeoReviewMessage {
    public static let limitBytes = 32 * 1024
    public static let maxQuoteLines = 6

    /// `agent` is part of the spec's signature but the message text doesn't name it.
    public static func format(
        comments: [LeoReviewComment],
        note: String,
        scope: LeoDiffScope,
        base: String?,
        agent _: String
    ) -> LeoReviewMessageResult {
        let ordered = comments.sorted { lhs, rhs in
            (lhs.path, lhs.line, lhs.createdAt.timeIntervalSince1970) < (rhs.path, rhs.line, rhs.createdAt.timeIntervalSince1970)
        }
        let fileCount = Set(ordered.map(\.path)).count
        let header = "Review of your changes (\(scopePhrase(scope, base: base)), \(count(fileCount, "file")), \(count(ordered.count, "comment"))):"

        // Drop quotes from the last comment backwards until the message fits.
        for dropped in 0...ordered.count {
            let text = render(header: header, note: note, comments: ordered, quotesFrom: ordered.count - dropped)
            if text.utf8.count <= limitBytes { return .ok(text) }
        }
        return .tooLong
    }

    private static func count(_ n: Int, _ noun: String) -> String {
        "\(n) \(noun)\(n == 1 ? "" : "s")"
    }

    private static func scopePhrase(_ scope: LeoDiffScope, base: String?) -> String {
        switch scope {
        case .allChanges: base.map { "All changes vs \($0)" } ?? "All changes"
        case .uncommitted: "Uncommitted changes"
        case .commit(let sha): "commit \(sha.prefix(7))"
        }
    }

    /// Comments at index `< quotesFrom` keep their code quote.
    private static func render(header: String, note: String, comments: [LeoReviewComment], quotesFrom: Int) -> String {
        var sections = [header]
        let trimmedNote = note.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedNote.isEmpty { sections.append(trimmedNote) }

        var index = 0
        var currentPath: String?
        var fileLines: [String] = []
        func flush() {
            if let currentPath { sections.append((["## \(currentPath)"] + fileLines).joined(separator: "\n")) }
            fileLines = []
        }
        for comment in comments {
            if comment.path != currentPath {
                flush()
                currentPath = comment.path
            }
            fileLines.append(entry(comment, quoted: index < quotesFrom))
            index += 1
        }
        flush()
        return sections.joined(separator: "\n\n")
    }

    private static func entry(_ comment: LeoReviewComment, quoted: Bool) -> String {
        let location = "L\(comment.line) (\(comment.side.rawValue)\(comment.isOutdated ? ", outdated" : "")):"
        var lines = ["- \(location)"]
        if quoted, let fence = quote(comment) { lines += fence }
        lines += comment.body.components(separatedBy: "\n").map { "  \($0)" }
        return lines.joined(separator: "\n")
    }

    private static func quote(_ comment: LeoReviewComment) -> [String]? {
        let code = comment.lineText.components(separatedBy: "\n").prefix(maxQuoteLines)
        guard !comment.lineText.isEmpty else { return nil }
        let longestRun = code.map(backtickRun).max() ?? 0
        let fence = String(repeating: "`", count: max(3, longestRun + 1))
        return ["  \(fence)\(language(forPath: comment.path))"] + code.map { "  \($0)" } + ["  \(fence)"]
    }

    private static func backtickRun(_ line: String) -> Int {
        line.split(separator: "`", omittingEmptySubsequences: false).count > 1
            ? line.split(whereSeparator: { $0 != "`" }).map(\.count).max() ?? 0
            : 0
    }

    private static let languages: [String: String] = [
        "swift": "swift", "ts": "typescript", "tsx": "tsx", "js": "javascript", "jsx": "jsx",
        "py": "python", "rb": "ruby", "go": "go", "rs": "rust", "zig": "zig", "c": "c", "h": "c",
        "cpp": "cpp", "cc": "cpp", "m": "objc", "java": "java", "kt": "kotlin", "json": "json",
        "yml": "yaml", "yaml": "yaml", "md": "markdown", "sh": "bash", "zsh": "bash",
        "html": "html", "css": "css", "toml": "toml",
    ]

    private static func language(forPath path: String) -> String {
        languages[(path as NSString).pathExtension.lowercased()] ?? ""
    }
}
