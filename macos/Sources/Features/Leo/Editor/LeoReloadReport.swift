import Foundation
import LeoKit

/// What a silent reload of a clean buffer changed: the editor's highlight,
/// caret mapping, agent annotation and "Reloaded" notice all read it.
struct LeoReloadReport: Equatable, Sendable {
    /// The buffer's text just before this reload.
    let oldText: String
    /// The text on disk, now in the buffer.
    let newText: String
    /// Old → new, line by line; nil for a huge file (no highlight data).
    let lineDiff: LeoLineDiffResult?
    /// Lines this reload changed (the larger of the lines it removed and the
    /// lines it added or rewrote); nil for a huge file or a diff past the cap.
    let changedLineCount: Int?
    /// Old → new as the presentation maps carets and the scroll through it
    /// and tints the changed lines: one per report, worked out with
    /// `lineDiff`, off the main actor. Nil for a huge file.
    let reloadDiff: LeoReloadDiff?
    /// The text before the first reload of the burst this one joined (its
    /// own `oldText` when it starts one): what Undo Reload restores.
    let burstStartText: String
    /// Read-only because it is past the editable limit: notice only.
    let isHuge: Bool
    /// Whether Undo (and Undo Reload) can take this reload back; a read-only
    /// file's reload clears undo instead.
    let isUndoable: Bool
}

extension LeoReloadReport {
    /// What a report carries about how the lines changed.
    struct Diff: Sendable {
        let lineDiff: LeoLineDiffResult
        let changedLineCount: Int?
        let reloadDiff: LeoReloadDiff?
    }

    /// Diffs `old` against `new` (off the main actor: it can take a while on
    /// a large file).
    static func diff(from old: String, to new: String) async -> Diff {
        await Task.detached(priority: .userInitiated) {
            // One Myers run: the change bars come from the mapping's hunks.
            let reloadDiff = try? LeoReloadDiff(from: old, to: new)
            let result = reloadDiff?.lineDiff ?? .tooLarge
            return Diff(lineDiff: result, changedLineCount: changedLineCount(result, old: old, new: new), reloadDiff: reloadDiff)
        }.value
    }

    /// The larger of the old lines replaced or removed and the new lines
    /// added or rewritten; nil past the diff cap.
    static func changedLineCount(_ diff: LeoLineDiffResult, old: String, new: String) -> Int? {
        guard case .changes(let changes) = diff else { return nil }
        let newChanged = changes.reduce(0) { count, change in
            switch change {
            case .added(let lines), .modified(let lines): count + lines.count
            case .deleted: count
            }
        }
        let unchanged = lineCount(of: new) - newChanged
        return max(newChanged, lineCount(of: old) - unchanged)
    }

    /// Lines as `LeoLineDiff` counts them: each ends at "\n" (so a CRLF is
    /// one), plus an unterminated last line.
    static func lineCount(of text: String) -> Int {
        let utf8 = text.utf8
        let terminated = utf8.reduce(0) { $0 + ($1 == UInt8(ascii: "\n") ? 1 : 0) }
        return terminated + (utf8.last.map { $0 == UInt8(ascii: "\n") ? 0 : 1 } ?? 0)
    }
}
