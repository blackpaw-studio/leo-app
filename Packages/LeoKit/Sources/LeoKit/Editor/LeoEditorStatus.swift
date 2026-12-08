import Foundation

public struct LeoEditorStatus: Equatable, Sendable {
    public var branch: String?
    public var machine: String
    public var line: Int
    public var column: Int
    public var indentation: LeoIndentation
    public var lineEndings: LeoLineEndings.Style
    public var language: String
    public var cursorCount: Int
    /// What the file's state on disk means for the buffer, shown beside the machine.
    public var warning: Warning?

    /// A buffer whose unsaved edits can't be saved until the person resolves the disk state.
    public enum Warning: Equatable, Sendable {
        case changedOnDisk
        case deletedOnDisk

        public var text: String {
            switch self {
            case .changedOnDisk: "Changed on disk · not saved"
            case .deletedOnDisk: "Deleted on disk · not saved"
            }
        }

        /// A conflict always warns (the buffer is dirty by definition); a deleted file only
        /// while the buffer still holds edits.
        public init?(isChangedOnDisk: Bool, isDeletedOnDisk: Bool, isDirty: Bool) {
            if isChangedOnDisk { self = .changedOnDisk } else if isDeletedOnDisk, isDirty { self = .deletedOnDisk } else { return nil }
        }
    }

    public init(
        branch: String?, machine: String, line: Int, column: Int, indentation: LeoIndentation,
        lineEndings: LeoLineEndings.Style, language: String, cursorCount: Int, warning: Warning? = nil
    ) {
        self.branch = branch
        self.machine = machine
        self.line = line
        self.column = column
        self.indentation = indentation
        self.lineEndings = lineEndings
        self.language = language
        self.cursorCount = cursorCount
        self.warning = warning
    }

    /// Where the file lives: This Mac, or the machine and how it is reached.
    /// A remote file with a save waiting on the connection reads "<machine> · offline · Unsaved · saves on reconnect".
    public static func machineText(host: LeoHostID, isOffline: Bool, isPendingSave: Bool = false) -> String {
        switch host {
        case .local: "This Mac"
        case .remote(let name) where isPendingSave: "\(name) · offline · Unsaved · saves on reconnect"
        case .remote(let name): "\(name) · \(isOffline ? "offline" : "SFTP")"
        }
    }

    /// 1-based line and column (UTF-16 units from the line start) of `offset`, clamped to the text.
    public static func position(of offset: Int, in index: LeoLineIndex) -> (line: Int, column: Int) {
        let clamped = min(max(offset, 0), index.length)
        let line = index.line(at: clamped)
        let start = index.range(ofLine: line)?.lowerBound ?? 0
        return (line + 1, clamped - start + 1)
    }

    /// What the status bar shows, left to right. The cursor count appears only above one.
    public var segments: [String] {
        var result: [String] = []
        if let branch { result.append(branch) }
        result.append(machine)
        if let warning { result.append(warning.text) }
        if cursorCount > 1 { result.append("\(cursorCount) cursors") }
        result += ["Ln \(line), Col \(column)", indentation.label, "UTF-8", lineEndings.label, language]
        return result
    }
}
