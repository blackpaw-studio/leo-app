import Foundation

/// Thrown by the git/rg output parsers when the bytes don't have the documented shape.
public enum LeoGitParseError: Error, Equatable, Sendable {
    /// The output ended in the middle of a record.
    case truncated(String)
    /// A record was present but not in the expected format.
    case malformed(String)
}
