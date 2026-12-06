import Foundation

/// The outcome of reverting one hunk in memory.
public enum LeoRevertResult: Sendable, Equatable {
    /// The whole text with the hunk undone.
    case applied(String)
    /// The hunk's changed text is not (uniquely) where it was, so nothing was touched.
    case noLongerApplies
}

/// Which side of a hunk a line range is measured on.
public enum LeoPatchSide: Sendable {
    case old, new
}

/// Builds the patches the review surface applies: hunk-sized Stage and Unstage patches for
/// `git apply --cached [-R]`, and the in-memory Revert of a hunk.
///
/// A wrong patch stages the wrong lines in a user's repository, so every builder refuses (nil)
/// rather than guess: binary and submodule diffs, text that isn't valid UTF-8 (re-encoding it
/// would change bytes), and paths that can't be addressed (U+FFFD, as the exec layer refuses).
///
/// Line ranges (`within`) are 1-based and half-open, like `newStart ..< newStart + newCount`.
/// An empty range `a ..< a` is the gap after line `a`, which is how git writes a hunk with a
/// zero count (`+a,0`). Use ``changedRange(of:side:)`` to get the range of a shown hunk.
public enum LeoPatchBuilder {
    /// The modes of a regular file, an executable and a symlink: the only entries a hunk patch
    /// can create or delete. A submodule (160000) has no hunks to patch.
    private static let patchableModes: Set<String> = ["100644", "100755", "120000"]

    // MARK: Ranges

    /// The lines a hunk actually changes on one side, without its context. Matching on this
    /// (not on the context-padded `@@` range) keeps a neighbouring hunk whose context merely
    /// touches the shown hunk's context out of the patch.
    public static func changedRange(of hunk: LeoHunk, side: LeoPatchSide) -> Range<Int> {
        let extent = changedExtent(of: hunk, side: side)
        return extent.isPoint ? extent.low..<extent.low : (extent.low + 1)..<(extent.high + 1)
    }

    /// A span in line-boundary coordinates: line `n` is `[n - 1, n)`, a gap after line `n` is
    /// the point `n`.
    private struct Extent {
        var low: Int
        var high: Int
        var isPoint: Bool { low == high }

        init(low: Int, high: Int) { (self.low, self.high) = (low, high) }

        init(range: Range<Int>) {
            self = range.isEmpty ? Extent(low: range.lowerBound, high: range.lowerBound)
                : Extent(low: range.lowerBound - 1, high: range.upperBound - 1)
        }

        /// Whether a gap at `point` (a deletion's position) falls in this span, ends included:
        /// a replacement's removal sits at the span's start, a trailing deletion at its end.
        func contains(point: Int) -> Bool { low <= point && point <= high }
    }

    private static func changedExtent(of hunk: LeoHunk, side: LeoPatchSide) -> Extent {
        let (start, count) = side == .old ? (hunk.oldStart, hunk.oldCount) : (hunk.newStart, hunk.newCount)
        var cursor = count == 0 ? start : start - 1
        var changed: Extent?
        func widen(to span: Extent) {
            changed = changed.map { Extent(low: min($0.low, span.low), high: max($0.high, span.high)) } ?? span
        }
        for line in hunk.lines {
            switch (line.kind, side) {
            case (.context, _):
                cursor += 1
            case (.added, .new), (.removed, .old):
                widen(to: Extent(low: cursor, high: cursor + 1))
                cursor += 1
            case (.added, .old), (.removed, .new):
                widen(to: Extent(low: cursor, high: cursor))
            case (.noNewlineMarker, _):
                break
            }
        }
        return changed ?? Extent(low: cursor, high: cursor)
    }

    // MARK: Stage / Unstage

    /// The changes of git's index→worktree diff that fall inside `within` (the shown hunk's
    /// worktree range), as a patch for `git apply --cached`. Git's grouping can differ from the
    /// shown hunk's, so a git hunk is split (as `git add -p` does) and only the changes inside
    /// `within` are staged; the context is the index's, so filters and CRLF are accounted for.
    /// A removal touching the very edge of `within` counts as inside; it is indistinguishable
    /// from a replacement's own removal. An added or deleted file needs its mode (`newMode` /
    /// `oldMode`), or nil comes back: a synthesised diff for an untracked file must set it.
    public static func stagePatch(indexToWorktree file: LeoFileDiff, within: Range<Int>) -> Data? {
        guard !file.isBinary, !file.isSubmodule, file.isValidUTF8,
            let path = addressable(file.path, file.oldPath)
        else { return nil }
        return patch(
            path: path, kind: kind(of: file.status), mode: file.status == .deleted ? file.oldMode : file.newMode,
            hunks: file.hunks, side: .new, within: within)
    }

    /// The changes of the HEAD→index diff, built from the two blob texts, that fall inside
    /// `within` (the shown hunk's HEAD-side range, which unstaged edits don't move), split as
    /// for ``stagePatch(indexToWorktree:within:)``. Apply it
    /// with `git apply --cached -R`. `head` is nil for a file the index adds, `index` nil for
    /// one it deletes; for those `mode` (the entry's `100644`, `100755` or `120000`) is required,
    /// and nil comes back without it, since the patch recreates the entry with that mode. Both texts must be valid UTF-8: a lossy decode would change bytes.
    /// An empty added file has no hunks, so this returns nil; use `unstageFile` for it.
    public static func unstagePatch(
        path: String, oldPath: String? = nil, head: String?, index: String?, mode: String? = nil, within: Range<Int>
    ) -> Data? {
        guard head != nil || index != nil, let path = addressable(path, oldPath),
            case .hunks(let hunks) = try? LeoHunkBuilder.hunks(old: head ?? "", new: index ?? "", context: 3)
        else { return nil }
        let kind: FileKind = head == nil ? .added : index == nil ? .deleted : .modified
        return patch(path: path, kind: kind, mode: mode, hunks: hunks, side: .old, within: within)
    }

    private enum FileKind { case added, deleted, modified }

    private static func kind(of status: LeoFileChangeStatus) -> FileKind {
        switch status {
        case .added: .added
        case .deleted: .deleted
        case .modified, .renamed, .copied: .modified
        }
    }

    /// The path a header may name, or nil when either path can't be handed to git. Renames
    /// and copies are content patches against the file as the index holds it, so only the
    /// current path is named.
    private static func addressable(_ path: String, _ oldPath: String?) -> String? {
        guard !path.isEmpty, LeoGitPathText.isAddressable(path), oldPath.map(LeoGitPathText.isAddressable) ?? true
        else { return nil }
        return path
    }

    /// Writes the changes inside `within` (on `side`) as one file patch, split the way
    /// `git add -p` splits a hunk: the diff being selected from (index→worktree, or
    /// HEAD→index) may group lines the shown hunk doesn't, so a change outside `within`
    /// is left as it is in the index instead of moving with its git hunk.
    private static func patch(
        path: String, kind: FileKind, mode: String?, hunks: [LeoHunk], side: LeoPatchSide, within: Range<Int>
    ) -> Data? {
        // Creating or deleting an entry needs its true mode: guessing 100644 would drop an
        // executable's bit or turn a symlink into a regular file.
        if kind != .modified, !(mode.map(patchableModes.contains) ?? false) { return nil }
        var delta = 0
        var body = ""
        for hunk in hunks {
            switch narrowed(hunk, to: within, side: side) {
            case .refused: return nil
            case .noChange: continue
            case .hunk(let selected):
                body += render(selected, side: side, precedingDelta: delta)
                delta += selected.newCount - selected.oldCount
            }
        }
        return body.isEmpty ? nil : Data((header(path: path, kind: kind, mode: mode, reversed: side == .old) + body).utf8)
    }

    private enum Narrowing {
        case hunk(LeoHunk)
        case noChange
        case refused
    }

    /// `hunk` keeping only the changes inside `within`. A change on `side` is placed by its
    /// line number, the other side's by the gap it sits in. What's outside stays as the target
    /// file has it: for Stage a removal becomes context and an addition is dropped; for Unstage
    /// (applied reversed) an addition becomes context and a removal is dropped. A hunk with a
    /// `\ No newline` marker is only taken whole, since splitting it would detach the marker
    /// from its line.
    private static func narrowed(_ hunk: LeoHunk, to within: Range<Int>, side: LeoPatchSide) -> Narrowing {
        let span = Extent(range: within)
        let (start, count) = side == .old ? (hunk.oldStart, hunk.oldCount) : (hunk.newStart, hunk.newCount)
        var cursor = count == 0 ? start : start - 1
        var kept: [LeoHunkLine] = []
        var changedInside = false
        var changedOutside = false
        var hasMarker = false
        for line in hunk.lines {
            let isOnSide = line.kind == (side == .new ? .added : .removed)
            let isChange = line.kind == .added || line.kind == .removed
            if line.kind == .noNewlineMarker { hasMarker = true }
            let isInside: Bool
            if isOnSide || line.kind == .context {
                cursor += 1
                isInside = isOnSide && within.contains(cursor)
            } else {
                isInside = isChange && span.contains(point: cursor)
            }
            guard isChange else { kept.append(line); continue }
            if isInside {
                changedInside = true
                kept.append(line)
            } else {
                changedOutside = true
                if !isOnSide { kept.append(LeoHunkLine(kind: .context, text: line.text, oldNumber: nil, newNumber: nil)) }
            }
        }
        guard changedInside else { return .noChange }
        guard !(hasMarker && changedOutside) else { return .refused }
        let old = kept.filter { $0.kind != .added && $0.kind != .noNewlineMarker }.count
        let new = kept.filter { $0.kind != .removed && $0.kind != .noNewlineMarker }.count
        guard changedOutside || (old == hunk.oldCount && new == hunk.newCount) else { return .refused }
        return .hunk(LeoHunk(oldStart: hunk.oldStart, oldCount: old, newStart: hunk.newStart, newCount: new, symbol: "", lines: kept))
    }

    /// One hunk. The side the patch applies to is its anchor and keeps its start; the other
    /// start is recounted from it, past the line-count change of the hunks already written
    /// (git uses the new-side start as a position hint, so a stale one can land a duplicate).
    private static func render(_ hunk: LeoHunk, side: LeoPatchSide, precedingDelta: Int) -> String {
        func linesBefore(_ start: Int, _ count: Int) -> Int { count == 0 ? start : start - 1 }
        func start(afterBefore before: Int, _ count: Int) -> Int { count == 0 ? before : before + 1 }
        let oldStart: Int
        let newStart: Int
        if side == .new {  // Stage: applies forward onto the index, the old side
            oldStart = hunk.oldStart
            newStart = start(afterBefore: max(0, linesBefore(hunk.oldStart, hunk.oldCount) + precedingDelta), hunk.newCount)
        } else {  // Unstage: applies reversed onto the index, the new side
            newStart = hunk.newStart
            oldStart = start(afterBefore: max(0, linesBefore(hunk.newStart, hunk.newCount) - precedingDelta), hunk.oldCount)
        }
        var text = "@@ -\(oldStart),\(hunk.oldCount) +\(newStart),\(hunk.newCount) @@\n"
        for line in hunk.lines {
            switch line.kind {
            case .context: text += " " + line.text + "\n"
            case .added: text += "+" + line.text + "\n"
            case .removed: text += "-" + line.text + "\n"
            case .noNewlineMarker: text += line.text + "\n"
            }
        }
        return text
    }

    private static func header(path: String, kind: FileKind, mode: String?, reversed: Bool) -> String {
        let safeMode = mode ?? ""
        let oldName = kind == .added ? "/dev/null" : "a/" + path
        let newName = kind == .deleted ? "/dev/null" : "b/" + path
        var text = "diff --git \(quoted("a/" + path)) \(quoted("b/" + path))\n"
        if kind == .added { text += "new file mode \(safeMode)\n" }
        if kind == .deleted { text += "deleted file mode \(safeMode)\n" }
        // Applied with -R, git recreates a deleted entry as 100644 whatever `deleted file mode`
        // says (even for its own `git diff` output) unless the patch also carries the mode as a
        // `new mode`, which reversal turns into the entry's mode.
        if kind == .deleted, reversed { text += "new mode \(safeMode)\n" }
        text += "--- \(nameLine(oldName))\n+++ \(nameLine(newName))\n"
        return text
    }

    // MARK: Header paths

    /// A `---`/`+++` operand: git appends a TAB when the name holds a space, quoted or not.
    private static func nameLine(_ name: String) -> String {
        let text = quoted(name)
        return text.contains(" ") ? text + "\t" : text
    }

    /// `name` C-quoted the way git does when it holds a control character, `"`, `\` or any
    /// non-ASCII byte (the quoting git writes with `core.quotepath` on, which git reads either way).
    private static func quoted(_ name: String) -> String {
        let bytes = Array(name.utf8)
        guard bytes.contains(where: { $0 < 0x20 || $0 == 0x7F || $0 >= 0x80 || $0 == 0x22 || $0 == 0x5C }) else { return name }
        var text = "\""
        for byte in bytes {
            switch byte {
            case 0x22: text += "\\\""
            case 0x5C: text += "\\\\"
            case 0x20..<0x7F: text.unicodeScalars.append(Unicode.Scalar(byte))
            default: text += "\\" + String(byte, radix: 8).leftPadded(to: 3)
            }
        }
        return text + "\""
    }

    // MARK: Revert

    /// `current` with `hunk` undone, restoring the hunk's old lines from `base`.
    ///
    /// The hunk's new-side lines (context included) must still be in `current`, with the same
    /// line endings: first where the hunk says they are, else at the one place they occur in
    /// the whole text (the file shifted under the hunk). A second candidate, or none, is
    /// `.noLongerApplies`. So is a shifted match whose lines weren't unique in `shown` (the text
    /// the hunk's new side came from: the worktree when its diff was computed), and so is a
    /// `base` that isn't the text the hunk was computed from. A zero-width side (a pure deletion
    /// with no context) can't be verified, so it applies only at the hunk's own position. All
    /// three texts must be valid UTF-8.
    public static func revert(hunk: LeoHunk, from base: String, shownIn shown: String, in current: String) -> LeoRevertResult {
        let (oldSide, newSide) = sides(of: hunk)
        guard oldSide.count == hunk.oldCount, newSide.count == hunk.newCount else { return .noLongerApplies }

        let baseLines = TextLine.split(base)
        let oldIndex = hunk.oldCount == 0 ? hunk.oldStart : hunk.oldStart - 1
        guard oldIndex >= 0, oldIndex + oldSide.count <= baseLines.count,
            Array(baseLines[oldIndex..<(oldIndex + oldSide.count)]) == oldSide
        else { return .noLongerApplies }

        let currentLines = TextLine.split(current)
        let expected = hunk.newCount == 0 ? hunk.newStart : hunk.newStart - 1
        guard
            let at = matchPosition(
                of: newSide, in: currentLines, shownIn: TextLine.split(shown), expected: expected)
        else { return .noLongerApplies }
        let result = Array(currentLines[..<at]) + oldSide + Array(currentLines[(at + newSide.count)...])
        return .applied(TextLine.join(result))
    }

    /// Where `lines` sit in `text`: at `expected` if they match there, else at their one
    /// occurrence, provided they were also unique in `shown`, the text the hunk was computed
    /// from. Without that, an edit that made one block match its twin leaves a twin-shaped hole:
    /// once the block changes again, the only match left is the other block.
    private static func matchPosition(
        of lines: [TextLine], in text: [TextLine], shownIn shown: [TextLine], expected: Int
    ) -> Int? {
        if matches(lines, in: text, at: expected) { return expected }
        guard !lines.isEmpty, positions(of: lines, in: shown).count == 1 else { return nil }
        let found = positions(of: lines, in: text)
        return found.count == 1 ? found[0] : nil
    }

    private static func matches(_ lines: [TextLine], in text: [TextLine], at index: Int) -> Bool {
        index >= 0 && index + lines.count <= text.count && Array(text[index..<(index + lines.count)]) == lines
    }

    private static func positions(of lines: [TextLine], in text: [TextLine]) -> [Int] {
        guard lines.count <= text.count else { return [] }
        return (0...(text.count - lines.count)).filter { matches(lines, in: text, at: $0) }
    }

    /// The hunk's old and new lines with their line endings. A `\ No newline` marker removes the
    /// ending of the line before it, on the side(s) that line belongs to.
    private static func sides(of hunk: LeoHunk) -> (old: [TextLine], new: [TextLine]) {
        var old: [TextLine] = []
        var new: [TextLine] = []
        for (index, line) in hunk.lines.enumerated() {
            let hasEOL = !(index + 1 < hunk.lines.count && hunk.lines[index + 1].kind == .noNewlineMarker)
            let entry = TextLine(content: line.text, hasEOL: hasEOL)
            switch line.kind {
            case .context: old.append(entry); new.append(entry)
            case .removed: old.append(entry)
            case .added: new.append(entry)
            case .noNewlineMarker: break
            }
        }
        return (old, new)
    }

    /// One line of text split on `\n` only (a `\r` stays in the content, so CRLF survives).
    private struct TextLine: Equatable {
        let content: String
        /// False only for the last line of a text that doesn't end in a newline.
        let hasEOL: Bool

        static func split(_ text: String) -> [TextLine] {
            var lines: [TextLine] = []
            let bytes = text.utf8
            var start = bytes.startIndex
            for index in bytes.indices where bytes[index] == UInt8(ascii: "\n") {
                lines.append(TextLine(content: String(text[start..<index]), hasEOL: true))
                start = bytes.index(after: index)
            }
            if start != bytes.endIndex { lines.append(TextLine(content: String(text[start...]), hasEOL: false)) }
            return lines
        }

        /// Every line but the last ends in a newline, whatever its flag: something follows it.
        static func join(_ lines: [TextLine]) -> String {
            var text = ""
            for (index, line) in lines.enumerated() {
                text += line.content
                if index < lines.count - 1 || line.hasEOL { text += "\n" }
            }
            return text
        }
    }
}

private extension String {
    func leftPadded(to length: Int) -> String { String(repeating: "0", count: max(0, length - count)) + self }
}
