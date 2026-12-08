import Foundation

/// Builds a `LeoFileList` from NUL-separated path records arriving in arbitrary chunks. Paths
/// are unique (git lists an unmerged path once per stage) in first-seen order, and the cap
/// counts unique paths: the `limit + 1`th distinct path marks the list truncated.
struct LeoFileListAccumulator {
    let limit: Int
    private(set) var isTruncated = false
    private var pending = Data()
    private var seen: Set<String> = []
    private var paths: [String] = []
    private var lossy: Set<String> = []

    init(limit: Int) { self.limit = limit }

    mutating func consume(_ chunk: Data) {
        pending.append(chunk)
        var start = pending.startIndex
        while !isTruncated, let nul = pending[start...].firstIndex(of: 0) {
            admit(pending[start..<nul])
            start = pending.index(after: nul)
        }
        pending = isTruncated ? Data() : Data(pending[start...])
    }

    /// Admits a final record that had no terminating NUL.
    mutating func finish() {
        if !isTruncated, !pending.isEmpty { admit(pending[...]) }
        pending = Data()
    }

    func list(forcingTruncation: Bool) -> LeoFileList {
        LeoFileList(paths: paths, isTruncated: isTruncated || forcingTruncation, lossyPaths: lossy)
    }

    private mutating func admit(_ record: Data.SubSequence) {
        guard !record.isEmpty else { return }
        let decoded = LeoGitPathText.decode(record)
        guard seen.insert(decoded.text).inserted else { return }
        guard paths.count < limit else {
            isTruncated = true
            return
        }
        paths.append(decoded.text)
        if decoded.isLossy { lossy.insert(decoded.text) }
    }
}
