import Foundation

/// Why Replace All (or its undo) left a file alone. Every skipped file is listed, never dropped.
enum LeoReplaceSkipReason: Hashable, Sendable {
    /// The file or buffer changed between planning and writing (or, for undo, since Replace All).
    case changed
    /// Over the editable limit (5 MB).
    case tooLarge
    /// Open read-only in the editor.
    case readOnly
    /// Binary or not UTF-8.
    case notText
    /// Its name isn't UTF-8, so its path can't be named exactly.
    case lossyPath
    /// It no longer exists.
    case deleted
    /// The path leaves the workspace (`..`, absolute, or through a symlink).
    case outsideWorkspace
    /// Its buffer was closed before Undo Replace All.
    case closed
    /// Reading or writing failed; carries the reason.
    case failed(String)
}

struct LeoReplaceSkip: Hashable, Sendable {
    /// As the search reported it (relative to the workspace).
    let path: String
    let reason: LeoReplaceSkipReason
}

/// What the confirmation sheet shows: the planner's counts on the real content (plan decision 5).
struct LeoReplaceAllConfirmation: Equatable, Sendable {
    let replacements: Int
    let files: Int
    /// Files found unfit while planning; they will not be touched.
    let skipped: [LeoReplaceSkip]
    /// The Replace field's text as planned: what each match becomes.
    let replacement: String

    /// Longest replacement the sheet quotes in full.
    static let shownReplacementLength = 120

    var title: String {
        "Replace \(LeoReplaceText.count(replacements, "occurrence")) in \(LeoReplaceText.count(files, "file"))?"
    }

    var detail: String {
        let shown = replacement.count > Self.shownReplacementLength
            ? String(replacement.prefix(Self.shownReplacementLength)) + "…" : replacement
        var lines = ["Each match becomes “\(shown)”.", "Open files are changed in the editor and left unsaved; the others are written now."]
        lines += LeoReplaceText.lines(for: skipped, context: .planned)
        return lines.joined(separator: "\n")
    }
}

/// What Replace All (or Replace in This File) did.
struct LeoReplaceAllReport: Equatable, Sendable {
    let replacements: Int
    let files: Int
    let skipped: [LeoReplaceSkip]
    /// Undo Replace All has something to restore.
    let canUndo: Bool

    var message: String { "Replaced \(LeoReplaceText.count(replacements, "occurrence")) in \(LeoReplaceText.count(files, "file"))." }
    var skippedLines: [String] { LeoReplaceText.lines(for: skipped, context: .replaced) }
}

/// What Undo Replace All restored, and what it couldn't.
struct LeoReplaceUndoReport: Equatable, Sendable {
    let restored: Int
    let notRestored: [LeoReplaceSkip]

    var lines: [String] {
        ["Restored \(LeoReplaceText.count(restored, "file"))."] + LeoReplaceText.lines(for: notRestored, context: .undone)
    }
}

enum LeoReplaceAllStart: Equatable, Sendable {
    /// Planned; waiting for `confirm()` (the sheet's Replace, or the fixture's `confirm`).
    case confirm(LeoReplaceAllConfirmation)
    /// Not started; carries the reason (offline, no results, planning stopped).
    case refused(String)
}

enum LeoReplaceAllOutcome: Equatable, Sendable {
    case done(LeoReplaceAllReport)
    case refused(String)
}

/// The navigator's notice after a replace or its undo.
struct LeoReplaceNotice: Equatable, Sendable {
    let lines: [String]
    let canUndo: Bool
    /// Replace All is planning: the notice shows its progress and offers Cancel.
    var isPlanning = false
}

enum LeoReplaceText {
    enum Context { case planned, replaced, undone }

    static func count(_ value: Int, _ noun: String) -> String {
        "\(value.formatted(.number.locale(Locale(identifier: "en_US")))) \(noun)\(value == 1 ? "" : "s")"
    }

    /// Paths named per line; the rest are counted ("and 3 more").
    static let pathLimit = 5

    /// One line per reason, in a fixed order, naming the files; failures one line per message.
    static func lines(for skipped: [LeoReplaceSkip], context: Context) -> [String] {
        let groups = Dictionary(grouping: skipped, by: \.reason)
        let order: [LeoReplaceSkipReason] = [.changed, .deleted, .closed, .readOnly, .tooLarge, .notText, .lossyPath, .outsideWorkspace]
        var lines = order.compactMap { reason -> String? in
            guard let files = groups[reason], !files.isEmpty else { return nil }
            return "\(phrase(reason, count: files.count, context: context)): \(paths(files))"
        }
        var failures: [(message: String, files: [LeoReplaceSkip])] = []
        for skip in skipped {
            guard case .failed(let message) = skip.reason else { continue }
            if let index = failures.firstIndex(where: { $0.message == message }) {
                failures[index].files.append(skip)
            } else {
                failures.append((message, [skip]))
            }
        }
        lines += failures.map { failure in
            "\(phrase(.failed(failure.message), count: failure.files.count, context: context)) (\(failure.message)): \(paths(failure.files))"
        }
        return lines
    }

    private static func paths(_ files: [LeoReplaceSkip]) -> String {
        let named = files.prefix(pathLimit).map(\.path).joined(separator: ", ")
        return files.count > pathLimit ? "\(named) and \(files.count - pathLimit) more" : named
    }

    private static func phrase(_ reason: LeoReplaceSkipReason, count: Int, context: Context) -> String {
        let files = count == 1 ? "1 file" : "\(count) files"
        let was = count == 1 ? "was" : "were"
        let not = context == .undone ? "not restored" : (context == .planned ? "will not be modified" : "not modified")
        let tail = context == .planned ? not : "\(was) \(not)"
        switch reason {
        case .changed:
            return "\(files) changed since \(context == .undone ? "Replace All" : "the search") and \(tail)"
        case .deleted: return "\(files) no longer exist\(count == 1 ? "s" : "") and \(tail)"
        case .closed: return "\(files) closed since Replace All and \(tail)"
        case .readOnly: return "\(files) open read-only \(tail)"
        case .tooLarge: return "\(files) over 5 MB \(tail)"
        case .notText: return "\(files) not UTF-8 text \(tail)"
        case .lossyPath: return "\(files) with a name that isn't UTF-8 \(tail)"
        case .outsideWorkspace: return "\(files) outside the workspace \(tail)"
        case .failed: return "\(files) \(tail)"
        }
    }
}
