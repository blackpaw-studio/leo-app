import Foundation

/// Parses the output of `git diff` / `git show` (plain unified diffs, `diff.noprefix=false`).
public enum LeoUnifiedDiffParser {
    private static let newline = UInt8(ascii: "\n")

    public static func parse(_ data: Data) throws -> [LeoFileDiff] {
        var lines = LeoDiffLineCursor(data)
        var files: [LeoFileDiff] = []
        while let line = lines.peek() {
            if line.hasPrefix("diff --git ") {
                files.append(try parseFile(&lines))
            } else {
                lines.advance()  // e.g. "* Unmerged path x" before the first file
            }
        }
        return files
    }

    // MARK: File

    private struct Header {
        var oldPath: String?
        var newPath: String?
        var renameFrom: String?
        var renameTo: String?
        var copyFrom: String?
        var copyTo: String?
        var similarity: Int?
        var oldMode: String?
        var newMode: String?
        var isNew = false
        var isDeleted = false
        var isBinary = false
        var oldBlob: String?
        var newBlob: String?
        var indexMode: String?
    }

    private static func parseFile(_ lines: inout LeoDiffLineCursor) throws -> LeoFileDiff {
        let diffLine = lines.next()!
        var header = Header()
        while let line = lines.peek(), !line.hasPrefix("diff --git "), !line.hasPrefix("@@ ") {
            lines.advance()
            apply(line, to: &header)
        }
        var hunks: [LeoHunk] = []
        var isValid = true
        while let line = lines.peek(), line.hasPrefix("@@ ") {
            lines.advance()
            hunks.append(try parseHunk(header: line, lines: &lines, isValidUTF8: &isValid))
        }

        let status: LeoFileChangeStatus =
            header.renameTo != nil ? .renamed : header.copyTo != nil ? .copied
            : header.isNew ? .added : header.isDeleted ? .deleted : .modified
        let (fallbackOld, fallbackNew) = splitDiffLine(diffLine)
        let path = header.renameTo ?? header.copyTo ?? header.newPath ?? header.oldPath
            ?? (status == .deleted ? fallbackOld : fallbackNew) ?? fallbackNew
        guard let path, !path.isEmpty else { throw LeoGitParseError.malformed("no path in \(diffLine.prefix(60))") }
        let modes = [header.oldMode, header.newMode, header.indexMode].compactMap { $0 }
        return LeoFileDiff(
            path: path, oldPath: header.renameFrom ?? header.copyFrom, status: status, similarity: header.similarity,
            oldMode: header.oldMode, newMode: header.newMode, isBinary: header.isBinary,
            isSubmodule: modes.contains("160000"), hunks: hunks, isValidUTF8: isValid,
            oldBlob: header.oldBlob, newBlob: header.newBlob)
    }

    private static func apply(_ line: String, to header: inout Header) {
        func value(after prefix: String) -> String? { line.hasPrefix(prefix) ? String(line.dropFirst(prefix.count)) : nil }
        if let mode = value(after: "old mode ") {
            header.oldMode = mode
        } else if let mode = value(after: "new mode ") {
            header.newMode = mode
        } else if let mode = value(after: "deleted file mode ") {
            header.isDeleted = true
            header.oldMode = mode
        } else if let mode = value(after: "new file mode ") {
            header.isNew = true
            header.newMode = mode
        } else if let score = value(after: "similarity index ") {
            header.similarity = Int(score.dropLast())
        } else if let path = value(after: "rename from ") {
            header.renameFrom = unquoted(path)
        } else if let path = value(after: "rename to ") {
            header.renameTo = unquoted(path)
        } else if let path = value(after: "copy from ") {
            header.copyFrom = unquoted(path)
        } else if let path = value(after: "copy to ") {
            header.copyTo = unquoted(path)
        } else if let rest = value(after: "index ") {
            applyIndex(rest, to: &header)
        } else if let path = value(after: "--- ") {
            header.oldPath = diffPath(path, prefix: "a/")
        } else if let path = value(after: "+++ ") {
            header.newPath = diffPath(path, prefix: "b/")
        } else if line.hasPrefix("Binary files ") || line == "GIT binary patch" {
            header.isBinary = true
        }
    }

    private static func applyIndex(_ rest: String, to header: inout Header) {
        let parts = rest.split(separator: " ")
        guard let blobs = parts.first else { return }
        let ends = blobs.components(separatedBy: "..")
        if ends.count == 2 { (header.oldBlob, header.newBlob) = (ends[0], ends[1]) }
        if parts.count > 1 { header.indexMode = String(parts[1]) }
    }

    // MARK: Paths

    private static func unquoted(_ text: String) -> String {
        text.hasPrefix("\"") ? (LeoGitQuotedPath.unquote(text) ?? text) : text
    }

    /// The path of a `---`/`+++` line: unquoted, minus the `a/`/`b/` prefix, nil for `/dev/null`.
    private static func diffPath(_ raw: String, prefix: String) -> String? {
        var text = raw
        // git appends a TAB when the path contains a space, quoted or not. A real TAB in a name
        // is escaped as \t inside quotes, so a raw trailing one is always padding.
        if text.hasSuffix("\t") { text.removeLast() }
        if text.hasPrefix("\"") { text = LeoGitQuotedPath.unquote(text) ?? text }
        if text == "/dev/null" { return nil }
        return text.hasPrefix(prefix) ? String(text.dropFirst(prefix.count)) : text
    }

    /// Splits `diff --git a/X b/Y` the way git does when nothing else names the path.
    /// With no rename lines, X and Y are the same path, so the split is in the middle.
    private static func splitDiffLine(_ line: String) -> (old: String?, new: String?) {
        let bytes = Array(line.dropFirst("diff --git ".count).utf8)
        if bytes.first == UInt8(ascii: "\"") {
            guard let first = LeoGitQuotedPath.scanQuoted(bytes, from: 0) else { return (nil, nil) }
            let old = strip(String(lossyUTF8: first.decoded), "a/")
            var next = first.end
            while next < bytes.count, bytes[next] == UInt8(ascii: " ") { next += 1 }
            if let second = LeoGitQuotedPath.scanQuoted(bytes, from: next) {
                return (old, strip(String(lossyUTF8: second.decoded), "b/"))
            }
            return (old, strip(String(lossyUTF8: bytes[next...]), "b/"))
        }
        let rest = String(lossyUTF8: bytes)
        guard rest.hasPrefix("a/") else { return (nil, nil) }
        let body = rest.dropFirst(2)
        // "<P> b/<P>" has length 2|P| + 3 when both sides are the same path.
        let total = body.count
        if total >= 5, (total - 3) % 2 == 0 {
            let half = (total - 3) / 2
            let left = body.prefix(half)
            if body.dropFirst(half).hasPrefix(" b/"), body.dropFirst(half + 3) == left {
                return (String(left), String(left))
            }
        }
        if let split = body.range(of: " b/") {
            return (String(body[..<split.lowerBound]), String(body[split.upperBound...]))
        }
        return (nil, nil)
    }

    private static func strip(_ text: String, _ prefix: String) -> String {
        text.hasPrefix(prefix) ? String(text.dropFirst(prefix.count)) : text
    }

    // MARK: Hunks

    private static func parseHunk(header: String, lines: inout LeoDiffLineCursor, isValidUTF8: inout Bool) throws -> LeoHunk {
        let (oldRange, newRange, symbol) = try parseHunkHeader(header)
        var oldRemaining = oldRange.count
        var newRemaining = newRange.count
        var oldNumber = oldRange.start
        var newNumber = newRange.start
        var parsed: [LeoHunkLine] = []

        while oldRemaining > 0 || newRemaining > 0 {
            guard let raw = lines.nextRaw() else {
                throw LeoGitParseError.malformed("hunk ends before its header's line counts: \(header)")
            }
            guard let marker = raw.first else { throw LeoGitParseError.malformed("empty line inside hunk: \(header)") }
            let (text, valid) = decode(raw.dropFirst())
            if !valid { isValidUTF8 = false }
            switch marker {
            case UInt8(ascii: " "):
                parsed.append(LeoHunkLine(kind: .context, text: text, oldNumber: oldNumber, newNumber: newNumber))
                oldNumber += 1; newNumber += 1; oldRemaining -= 1; newRemaining -= 1
            case UInt8(ascii: "-"):
                parsed.append(LeoHunkLine(kind: .removed, text: text, oldNumber: oldNumber, newNumber: nil))
                oldNumber += 1; oldRemaining -= 1
            case UInt8(ascii: "+"):
                parsed.append(LeoHunkLine(kind: .added, text: text, oldNumber: nil, newNumber: newNumber))
                newNumber += 1; newRemaining -= 1
            case UInt8(ascii: "\\"):
                parsed.append(markerLine(raw))
            default:
                throw LeoGitParseError.malformed("unexpected line inside hunk: \(String(lossyUTF8: raw.prefix(40)))")
            }
            if oldRemaining < 0 || newRemaining < 0 { throw LeoGitParseError.malformed("hunk longer than its header: \(header)") }
        }
        // A `\ No newline` marker can trail the last counted line.
        while let next = lines.peekRaw(), next.first == UInt8(ascii: "\\") {
            parsed.append(markerLine(lines.nextRaw()!))
        }
        return LeoHunk(
            oldStart: oldRange.start, oldCount: oldRange.count, newStart: newRange.start, newCount: newRange.count,
            symbol: symbol, lines: parsed)
    }

    private static func markerLine(_ raw: ArraySlice<UInt8>) -> LeoHunkLine {
        LeoHunkLine(kind: .noNewlineMarker, text: decode(raw).text, oldNumber: nil, newNumber: nil)
    }

    private static func decode(_ bytes: ArraySlice<UInt8>) -> (text: String, valid: Bool) {
        let decoded = LeoTextDecoding.decode(Data(bytes))
        return (decoded.text, decoded.isValidUTF8)
    }

    private static func parseHunkHeader(_ header: String) throws -> (old: (start: Int, count: Int), new: (start: Int, count: Int), symbol: String) {
        // "@@ -a[,b] +c[,d] @@[ symbol]"
        let body = header.dropFirst(3)
        guard let close = body.range(of: " @@") else { throw LeoGitParseError.malformed("bad hunk header: \(header)") }
        let ranges = body[..<close.lowerBound].split(separator: " ")
        guard ranges.count == 2, ranges[0].hasPrefix("-"), ranges[1].hasPrefix("+"),
            let old = parseRange(ranges[0].dropFirst()), let new = parseRange(ranges[1].dropFirst())
        else { throw LeoGitParseError.malformed("bad hunk header: \(header)") }
        var symbol = String(body[close.upperBound...])
        if symbol.hasPrefix(" ") { symbol.removeFirst() }
        return (old, new, symbol)
    }

    private static func parseRange(_ text: Substring) -> (start: Int, count: Int)? {
        let parts = text.split(separator: ",", omittingEmptySubsequences: false)
        guard let start = Int(parts[0]), start >= 0 else { return nil }
        if parts.count == 1 { return (start, 1) }
        guard parts.count == 2, let count = Int(parts[1]), count >= 0 else { return nil }
        return (start, count)
    }
}

/// A forward cursor over the `\n`-separated lines of raw bytes.
struct LeoDiffLineCursor {
    private let bytes: [UInt8]
    private var position = 0

    init(_ data: Data) { bytes = Array(data) }

    func peekRaw() -> ArraySlice<UInt8>? {
        guard position < bytes.count else { return nil }
        let end = bytes[position...].firstIndex(of: UInt8(ascii: "\n")) ?? bytes.count
        return bytes[position..<end]
    }

    mutating func nextRaw() -> ArraySlice<UInt8>? {
        guard let line = peekRaw() else { return nil }
        position = Swift.min(line.endIndex + 1, bytes.count)
        return line
    }

    func peek() -> String? { peekRaw().map { String(lossyUTF8: $0) } }
    mutating func next() -> String? { nextRaw().map { String(lossyUTF8: $0) } }
    mutating func advance() { _ = nextRaw() }
}
