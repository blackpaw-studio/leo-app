import Foundation

/// How much of one directory a bounded listing may hold: entries, and the bytes of their names.
public struct LeoListingBudget: Equatable, Sendable {
    public let entries: Int
    public let nameBytes: Int

    public init(entries: Int, nameBytes: Int) {
        self.entries = max(0, entries)
        self.nameBytes = max(0, nameBytes)
    }

    /// The leading `entries` that fit, and whether any were left out.
    public func apply(to entries: some Sequence<LeoFileEntry>) -> LeoBoundedListing {
        var kept: [LeoFileEntry] = []
        var bytes = 0
        for entry in entries {
            let size = entry.name.utf8.count
            guard kept.count < self.entries, bytes + size <= nameBytes else {
                return LeoBoundedListing(entries: kept, isTruncated: true)
            }
            kept.append(entry)
            bytes += size
        }
        return LeoBoundedListing(entries: kept, isTruncated: false)
    }
}

/// A directory listing that stopped at its budget (`isTruncated`) or held everything.
public struct LeoBoundedListing: Equatable, Sendable {
    public let entries: [LeoFileEntry]
    public let isTruncated: Bool

    public init(entries: [LeoFileEntry], isTruncated: Bool) {
        self.entries = entries
        self.isTruncated = isTruncated
    }
}
