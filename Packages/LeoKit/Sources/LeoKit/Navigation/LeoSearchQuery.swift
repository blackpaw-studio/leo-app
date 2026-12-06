import Foundation

/// A project search as the user typed it.
public struct LeoSearchQuery: Sendable, Equatable {
    /// Stop collecting after this many matches or files.
    public static let maxMatches = 10_000
    public static let maxFiles = 2_000

    public var pattern: String
    public var isRegex: Bool
    public var matchCase: Bool
    public var wholeWord: Bool
    public var includeGlobs: [String]
    public var excludeGlobs: [String]

    public init(
        pattern: String, isRegex: Bool = false, matchCase: Bool = false, wholeWord: Bool = false,
        includeGlobs: [String] = [], excludeGlobs: [String] = []
    ) {
        self.pattern = pattern
        self.isRegex = isRegex
        self.matchCase = matchCase
        self.wholeWord = wholeWord
        self.includeGlobs = includeGlobs
        self.excludeGlobs = excludeGlobs
    }
}
