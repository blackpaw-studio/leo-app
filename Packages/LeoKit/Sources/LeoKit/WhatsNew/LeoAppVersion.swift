import Foundation

/// An app version such as `0.41.10`, compared by numeric component so 0.41.10
/// sorts after 0.41.9. Missing trailing components count as 0.
public struct LeoAppVersion: Comparable, Sendable, CustomStringConvertible {
    public let components: [Int]

    /// Nil unless every dot-separated component is a non-negative integer, so
    /// a tip build's commit hash never parses as a version.
    public init?(_ string: String) {
        let parts = string.split(separator: ".", omittingEmptySubsequences: false)
        let parsed = parts.compactMap { part -> Int? in
            guard !part.isEmpty, part.allSatisfy(\.isASCII), part.allSatisfy(\.isNumber) else { return nil }
            return Int(part)
        }
        guard !parts.isEmpty, parsed.count == parts.count else { return nil }
        components = parsed
    }

    public var description: String { components.map(String.init).joined(separator: ".") }

    public static func == (lhs: Self, rhs: Self) -> Bool { compare(lhs, rhs) == 0 }

    public static func < (lhs: Self, rhs: Self) -> Bool { compare(lhs, rhs) < 0 }

    private static func compare(_ lhs: Self, _ rhs: Self) -> Int {
        for index in 0..<max(lhs.components.count, rhs.components.count) {
            let left = index < lhs.components.count ? lhs.components[index] : 0
            let right = index < rhs.components.count ? rhs.components[index] : 0
            if left != right { return left < right ? -1 : 1 }
        }
        return 0
    }
}

extension LeoAppVersion: Hashable {
    public func hash(into hasher: inout Hasher) {
        var trimmed = components
        while trimmed.last == 0 { trimmed.removeLast() }
        hasher.combine(trimmed)
    }
}
