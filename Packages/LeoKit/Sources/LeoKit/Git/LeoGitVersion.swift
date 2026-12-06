import Foundation

/// A parsed `git version` result. Vendor suffixes ("(Apple Git-154)", ".windows.1") are ignored.
public struct LeoGitVersion: Sendable, Equatable, Hashable, Comparable, CustomStringConvertible {
    public let major: Int
    public let minor: Int
    public let patch: Int

    /// `git restore` arrived in 2.23, so older gits can't serve the IDE.
    public static let minimumSupported = LeoGitVersion(2, 23, 0)

    public init(_ major: Int, _ minor: Int, _ patch: Int) {
        self.major = major
        self.minor = minor
        self.patch = patch
    }

    public var isSupported: Bool { self >= Self.minimumSupported }

    public var description: String { "\(major).\(minor).\(patch)" }

    public static func < (lhs: LeoGitVersion, rhs: LeoGitVersion) -> Bool {
        (lhs.major, lhs.minor, lhs.patch) < (rhs.major, rhs.minor, rhs.patch)
    }

    /// Parses `git version 2.39.5 (Apple Git-154)` style output; nil for anything else.
    public static func parse(_ text: String) -> LeoGitVersion? {
        let prefix = "git version "
        guard let range = text.range(of: prefix) else { return nil }
        let token = text[range.upperBound...].prefix { !$0.isWhitespace }
        let numbers = token.split(separator: ".", omittingEmptySubsequences: false)
            .prefix(3).map { Int($0) }
        guard numbers.count >= 2, let major = numbers[0], let minor = numbers[1] else { return nil }
        let patch = numbers.count == 3 ? (numbers[2] ?? 0) : 0
        return LeoGitVersion(major, minor, patch)
    }
}
