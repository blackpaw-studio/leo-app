import Foundation

public enum LeoFileChangeStatus: Sendable, Equatable {
    case added, modified, deleted, renamed, copied
}

public struct LeoHunkLine: Sendable, Equatable {
    public enum Kind: Sendable, Equatable {
        case context, added, removed
        /// The `\ No newline at end of file` line that follows the line it describes.
        case noNewlineMarker
    }

    public let kind: Kind
    /// The line without its leading marker and without the trailing `\n` (a `\r` stays).
    /// For `.noNewlineMarker` this is the whole marker line.
    public let text: String
    public let oldNumber: Int?
    public let newNumber: Int?
}

public struct LeoHunk: Sendable, Equatable {
    public let oldStart: Int
    public let oldCount: Int
    public let newStart: Int
    public let newCount: Int
    /// The text after the second `@@` (git's "function" heading); empty when git printed none.
    public let symbol: String
    public let lines: [LeoHunkLine]
}

public struct LeoFileDiff: Sendable, Equatable {
    /// The path after the change (the old path for a deletion). Verbatim, never quoted.
    public let path: String
    /// The source path of a rename or copy.
    public let oldPath: String?
    public let status: LeoFileChangeStatus
    /// Rename or copy similarity, 0...100.
    public let similarity: Int?
    public let oldMode: String?
    public let newMode: String?
    public let isBinary: Bool
    public let isSubmodule: Bool
    public let hunks: [LeoHunk]
    /// False when any hunk line is not valid UTF-8 (the text was decoded lossily).
    public let isValidUTF8: Bool
    /// Abbreviated blob ids from the `index` line, when git printed one.
    public let oldBlob: String?
    public let newBlob: String?

    /// The same file's diff with other hunks: what a view shows when it works them out from texts that
    /// moved on from git's (unsaved edits, Hide Whitespace).
    public func replacingHunks(_ hunks: [LeoHunk]) -> LeoFileDiff {
        LeoFileDiff(
            path: path, oldPath: oldPath, status: status, similarity: similarity, oldMode: oldMode, newMode: newMode, isBinary: isBinary,
            isSubmodule: isSubmodule, hunks: hunks, isValidUTF8: isValidUTF8, oldBlob: oldBlob, newBlob: newBlob)
    }
}
