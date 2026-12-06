import Foundation

/// The Uncommitted scope's commit form, as rules: the message it commits, whether Commit is
/// enabled and why not, and the "Commits N files and M hunks to <branch>" line.
public enum LeoCommitForm {
    /// What the index holds, counted the way the form reads it: whole files, plus hunks of
    /// partly staged files (or those files themselves while their hunks aren't counted).
    public struct Staged: Sendable, Equatable {
        public struct Row: Sendable, Equatable {
            public let state: LeoFileStageState
            /// Staged hunks of a partly staged file; nil while not worked out.
            public let stagedHunks: Int?

            public init(state: LeoFileStageState, stagedHunks: Int?) {
                self.state = state
                self.stagedHunks = stagedHunks
            }
        }

        public let files: Int
        public let hunks: Int
        /// Partly staged files whose staged hunks aren't counted yet.
        public let partlyUncounted: Int

        public init(files: Int, hunks: Int, partlyUncounted: Int = 0) {
            self.files = files
            self.hunks = hunks
            self.partlyUncounted = partlyUncounted
        }

        public init(rows: [Row]) {
            var files = 0
            var hunks = 0
            var uncounted = 0
            for row in rows {
                switch row.state {
                case .staged: files += 1
                case .unstaged: break
                case .partly:
                    if let staged = row.stagedHunks { hunks += staged } else { uncounted += 1 }
                }
            }
            self.init(files: files, hunks: hunks, partlyUncounted: uncounted)
        }

        public var isEmpty: Bool { files == 0 && hunks == 0 && partlyUncounted == 0 }
    }

    public static let summaryReason = "Write a summary to commit"
    public static let nothingStagedReason = "Stage changes to commit"
    public static let detachedReason = "Detached HEAD: check out a branch to commit"

    /// The commit message: the summary, then a blank line and the description when there is
    /// one. Nil when the summary is blank (git would refuse an empty message, and a description
    /// alone would become the subject).
    public static func message(summary: String, description: String) -> String? {
        let subject = summary.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !subject.isEmpty else { return nil }
        let body = description.trimmingCharacters(in: .whitespacesAndNewlines)
        return body.isEmpty ? subject : subject + "\n\n" + body
    }

    /// Why Commit can't be pressed, in precedence order; nil when it can.
    public static func disabledReason(summary: String, staged: Staged, head: LeoChangeHeadState, offlineMachine: String?) -> String? {
        if let machine = offlineMachine { return LeoHunkActions.offlineReason(machine) }
        if case .detached = head { return detachedReason }
        if staged.isEmpty { return nothingStagedReason }
        if message(summary: summary, description: "") == nil { return summaryReason }
        return nil
    }

    /// "Commits 2 files and 2 hunks to feat/reopen-tab".
    public static func scopeLine(staged: Staged, head: LeoChangeHeadState) -> String {
        var parts: [String] = []
        if staged.files > 0 { parts.append(count(staged.files, "file")) }
        if staged.hunks > 0 { parts.append(count(staged.hunks, "hunk")) }
        if staged.partlyUncounted > 0 { parts.append("part of " + count(staged.partlyUncounted, "file")) }
        guard !parts.isEmpty else { return "Nothing staged" }
        let what = "Commits " + parts.joined(separator: " and ")
        switch head {
        case .branch(let name): return "\(what) to \(name)"
        case .detached(let sha): return "\(what) to \(sha)"
        case .unborn: return "\(what) as the first commit"
        }
    }

    private static func count(_ value: Int, _ noun: String) -> String {
        "\(value) \(noun)\(value == 1 ? "" : "s")"
    }
}
