import CryptoKit
import Foundation
import LeoKit

/// What "the same content" means for a file's Viewed mark.
enum LeoViewedContent {
    /// Git prints this blob id for a side that doesn't exist (a deleted file's new side).
    private static let absentBlob = "0"

    /// A stable id for what the reviewer was shown, or nil while the file's diff isn't loaded.
    /// - A text file is its new-side blob id when git printed a real one; otherwise a hash of the
    ///   diff itself (status, modes and every hunk line), which changes whenever the shown change does.
    /// - A binary is its size alone, because its blob id changes with bytes the reviewer can't see
    ///   and a size is what the row shows ("12 KB → 14 KB"). Without a size it falls back to the blob.
    static func id(for file: LeoChangedFile, binarySize: UInt64?) -> String? {
        guard file.state == .loaded else { return nil }
        let diff = file.diff
        if diff.isBinary {
            if let binarySize { return "size:\(binarySize)" }
            return diff.newBlob.map { "blob:\($0)" } ?? "binary"
        }
        if let blob = diff.newBlob, !blob.allSatisfy({ $0 == "0" }), blob != absentBlob { return "blob:\(blob)" }
        return "hash:\(hash(of: diff))"
    }

    private static func hash(of diff: LeoFileDiff) -> String {
        var hasher = SHA256()
        func feed(_ text: String) {
            hasher.update(data: Data(text.utf8))
            hasher.update(data: Data([0]))
        }
        feed("\(diff.status)")
        feed(diff.oldPath ?? "")
        feed(diff.oldMode ?? "")
        feed(diff.newMode ?? "")
        for hunk in diff.hunks {
            feed("@@ \(hunk.oldStart),\(hunk.oldCount) \(hunk.newStart),\(hunk.newCount)")
            for line in hunk.lines {
                feed("\(line.kind)")
                feed(line.text)
            }
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

/// The files a reviewer marked Viewed, each with the content it was marked at. There is one set
/// per row's model, so the agent is implicit. It lives for the session only.
struct LeoViewedSet: Equatable, Sendable {
    private(set) var marks: [String: String] = [:]

    /// True only while the file still has the content it was marked at.
    func contains(path: String, content: String) -> Bool { marks[path] == content }

    mutating func mark(path: String, content: String) { marks[path] = content }

    mutating func unmark(path: String) { marks[path] = nil }

    /// Drops the marks of files whose content is now different. A file `current` doesn't know
    /// (not loaded yet, or out of the set) keeps its mark: it only counts while its content matches.
    mutating func prune(current: [String: String]) {
        marks = marks.filter { path, content in current[path].map { $0 == content } ?? true }
    }
}
