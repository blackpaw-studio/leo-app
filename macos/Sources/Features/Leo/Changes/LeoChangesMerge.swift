import Foundation
import LeoKit

/// How a fresh file list is laid over what is already shown: what can be kept, what must be
/// fetched, and what stays on screen until its new diff lands.
enum LeoChangesMerge {
    /// A file as the *list* describes it. Loaded diffs carry their own, exact line counts, so
    /// only list-time values are comparable between two lists.
    struct Signature: Equatable, Sendable {
        var status: LeoFileChangeStatus
        var oldPath: String?
        var additions: Int?
        var deletions: Int?
        var isBinary: Bool
        var isLarge: Bool

        init(_ file: LeoChangedFile) {
            status = file.diff.status
            oldPath = file.diff.oldPath
            additions = file.additions
            deletions = file.deletions
            isBinary = file.diff.isBinary
            isLarge = file.state == .large
        }
    }

    struct Result: Sendable {
        /// What to show now, in list order.
        var display: [LeoChangedFile]
        /// The listed files whose diffs have to be fetched, in list order.
        var toLoad: [LeoChangedFile]
        var signatures: [String: Signature]
    }

    /// - Parameters:
    ///   - previous: the files on screen now.
    ///   - previousSignatures: what the last list said about them.
    ///   - forceAll: fetch every diff again (HEAD moved, a scope or whitespace change, an exact refresh).
    ///   - forced: paths to fetch again whatever the list says (a save in this row).
    static func merge(
        list: [LeoChangedFile], previous: [LeoChangedFile], previousSignatures: [String: Signature], forceAll: Bool, forced: Set<String>
    ) -> Result {
        let shown = Dictionary(previous.map { ($0.path, $0) }, uniquingKeysWith: { first, _ in first })
        var display: [LeoChangedFile] = []
        var toLoad: [LeoChangedFile] = []
        var signatures: [String: Signature] = [:]
        for file in list {
            let signature = Signature(file)
            signatures[file.path] = signature
            let old = shown[file.path]
            let isLoaded = old?.state == .loaded
            let unchanged = previousSignatures[file.path] == signature
            if let old, isLoaded, unchanged, !forceAll, !forced.contains(file.path) {
                display.append(old)
            } else if file.state == .listed {
                // The old diff stays up until the new one replaces it, so a refresh doesn't blank the view.
                display.append(isLoaded ? old ?? file : file)
                toLoad.append(file)
            } else {
                display.append(file)
            }
        }
        return Result(display: display, toLoad: toLoad, signatures: signatures)
    }
}
