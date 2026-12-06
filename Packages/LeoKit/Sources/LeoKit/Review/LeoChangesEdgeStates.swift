import Foundation

/// A binary file's size before and after, when they could be read (nil: unknown, or no such side).
public struct LeoBinarySizes: Sendable, Equatable {
    public let old: UInt64?
    public let new: UInt64?

    public init(old: UInt64?, new: UInt64?) {
        self.old = old
        self.new = new
    }
}

/// What a changed file shows in place of a side-by-side diff, and what can be done about it.
/// Nil from `describe` means the file has a diff to show.
public struct LeoFileNote: Sendable, Equatable {
    public enum Action: Sendable, Equatable { case open, loadAnyway }

    public static let loadingMessage = "Loading\u{2026}"
    public static let largeMessage = "Large diff"
    public static let undecodableMessage = "Can't show a diff for this encoding"

    public let message: String
    public let actions: [Action]

    public init(message: String, actions: [Action]) {
        self.message = message
        self.actions = actions
    }

    /// In the order the review decides: load state, then binary, encoding, submodule, a name git
    /// can't be given, and a mode change with no hunks.
    public static func describe(_ file: LeoChangedFile, sizes: LeoBinarySizes?) -> LeoFileNote? {
        let diff = file.diff
        let isLossy = isLossy(diff)
        let canOpen = diff.status != .deleted && !isLossy && !diff.isSubmodule
        let open: [Action] = canOpen ? [.open] : []
        switch file.state {
        case .listed: return LeoFileNote(message: loadingMessage, actions: [])
        case .large: return LeoFileNote(message: largeMessage, actions: [.loadAnyway] + open)
        case .failed(let reason): return LeoFileNote(message: reason, actions: [])
        case .loaded: break
        }
        if diff.isBinary { return LeoFileNote(message: binaryMessage(diff.status, sizes), actions: open) }
        if !diff.isValidUTF8 { return LeoFileNote(message: undecodableMessage, actions: open) }
        if diff.isSubmodule { return LeoFileNote(message: submoduleMessage(diff), actions: []) }
        if isLossy { return LeoFileNote(message: LeoHunkActions.lossyPathReason, actions: []) }
        if diff.hunks.isEmpty, diff.oldMode != diff.newMode { return LeoFileNote(message: modeMessage(diff), actions: open) }
        return nil
    }

    /// The path (or the one it was renamed from) was decoded with U+FFFD: git can't be given it.
    public static func isLossy(_ diff: LeoFileDiff) -> Bool {
        diff.path.unicodeScalars.contains("\u{FFFD}") || diff.oldPath?.unicodeScalars.contains("\u{FFFD}") == true
    }

    private static func binaryMessage(_ status: LeoFileChangeStatus, _ sizes: LeoBinarySizes?) -> String {
        switch status {
        case .added:
            return sized("Binary file added", sizes?.new.map(LeoByteSize.text))
        case .deleted:
            return sized("Binary file deleted", sizes?.old.map(LeoByteSize.text))
        case .modified, .renamed, .copied:
            guard let old = sizes?.old, let new = sizes?.new else { return "Binary file changed" }
            return "Binary file changed (\(LeoByteSize.text(old)) \u{2192} \(LeoByteSize.text(new)))"
        }
    }

    private static func sized(_ text: String, _ size: String?) -> String {
        size.map { "\(text) (\($0))" } ?? text
    }

    /// "Submodule changed (1234567 → fedcba0)" from the two `Subproject commit` lines git prints.
    private static func submoduleMessage(_ diff: LeoFileDiff) -> String {
        func commit(_ kind: LeoHunkLine.Kind) -> String? {
            let prefix = "Subproject commit "
            let line = diff.hunks.lazy.flatMap(\.lines).first { $0.kind == kind && $0.text.hasPrefix(prefix) }
            return line.map { String($0.text.dropFirst(prefix.count).prefix(7)) }
        }
        guard let old = commit(.removed), let new = commit(.added) else { return "Submodule changed" }
        return "Submodule changed (\(old) \u{2192} \(new))"
    }

    /// "File mode changed (644 → 755)": the permission digits when git's six-digit modes share a type.
    private static func modeMessage(_ diff: LeoFileDiff) -> String {
        func short(_ mode: String?) -> String? {
            guard let mode else { return nil }
            return mode.count == 6 ? String(mode.suffix(3)) : mode
        }
        guard let old = short(diff.oldMode), let new = short(diff.newMode) else { return "File mode changed" }
        return "File mode changed (\(old) \u{2192} \(new))"
    }
}

/// "12 KB": whole kilobytes and megabytes (1024-based), bytes below that. Locale-free so a message reads the same everywhere.
public enum LeoByteSize {
    public static func text(_ bytes: UInt64) -> String {
        if bytes < 1_024 { return "\(bytes) B" }
        let kilobytes = (Double(bytes) / 1_024).rounded()
        if kilobytes < 1_024 { return "\(Int(kilobytes)) KB" }
        let megabytes = Double(bytes) / 1_048_576
        return megabytes < 10 ? String(format: "%.1f MB", megabytes) : "\(Int(megabytes.rounded())) MB"
    }
}

/// The review list shows at most this many files; a larger change set says how many it left out.
public struct LeoChangesFileLimit: Sendable, Equatable {
    public static let maxFiles = 1_000

    public let shown: [LeoChangedFile]
    public let hidden: Int

    public static func apply(_ files: [LeoChangedFile], limit: Int = maxFiles) -> LeoChangesFileLimit {
        LeoChangesFileLimit(shown: Array(files.prefix(limit)), hidden: max(0, files.count - limit))
    }

    /// "and 37 more · Show All" (Show All is the button's label); nil when nothing was left out.
    public var moreText: String? {
        hidden > 0 ? "and \(hidden) more \u{00B7} Show All" : nil
    }
}

/// What the review says while its machine can't be reached and the shown changes are the cache.
public enum LeoChangesOffline {
    /// "as of 4 min ago · cached": the scope card's second line.
    public static func cachedText(capturedAt: Date, now: Date) -> String {
        "as of \(ageText(capturedAt: capturedAt, now: now)) \u{00B7} cached"
    }

    /// "4 min ago", "3 h ago", "2 d ago"; "just now" under a minute (or for a clock that ran backwards).
    public static func ageText(capturedAt: Date, now: Date) -> String {
        let seconds = now.timeIntervalSince(capturedAt)
        switch seconds {
        case ..<60: return "just now"
        case ..<3_600: return "\(Int(seconds / 60)) min ago"
        case ..<86_400: return "\(Int(seconds / 3_600)) h ago"
        default: return "\(Int(seconds / 86_400)) d ago"
        }
    }

    /// "Can't reach Dionysus.": the banner's title and the navigator's empty-state message.
    public static func title(machine: String) -> String { "Can't reach \(machine)." }

    public static func banner(machine: String, age: String) -> (title: String, detail: String) {
        (title(machine: machine), "Showing changes as of \(age). Stage, Revert and edits come back when it reconnects.")
    }
}

/// What the Changes navigator says instead of a list when git can't serve the folder.
public enum LeoChangesEmptyState {
    public static let notARepository = "Not a git repository"
    /// The browser's own wording for an agent with no folder.
    public static let noWorkspace = "This agent hasn't reported a workspace."

    /// The message for a git error that means "no review here"; nil for every other error.
    public static func message(for error: LeoGitError, machine: String) -> String? {
        switch error {
        case .notARepository, .unsafeRepository: notARepository
        case .gitMissing, .gitTooOld: "git \(LeoGitVersion.minimumSupported.major).\(LeoGitVersion.minimumSupported.minor) or later is needed on \(machine)"
        default: nil
        }
    }
}
