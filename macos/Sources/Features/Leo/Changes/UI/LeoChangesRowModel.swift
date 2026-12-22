import Foundation
import LeoKit

/// One navigator row, as data: what a changed file shows in the Changes navigator.
struct LeoChangesRowModel: Equatable, Identifiable {
    var id: String { path }
    let path: String
    /// The file's name, made safe to show.
    let name: String
    /// The folder, repo-relative; empty for a file at the top.
    let folder: String
    /// A, M, D, R or C; ? for a file git doesn't track yet.
    let statusLetter: String
    /// Numstat counts; nil for a binary file.
    let additions: Int?
    let deletions: Int?
    /// The counts came from the list and the diff isn't loaded yet (an untracked file's total moves
    /// when its content is read).
    let areCountsProvisional: Bool
    let commentCount: Int
    /// The orange dot: git status lists the file, so the working tree differs from HEAD.
    let hasUncommittedEdits: Bool
    let isViewed: Bool
    let isBinary: Bool
    /// False for a name git can't be asked about (a lossy decode): Viewed and Comment work; nothing that changes the file does.
    let isUsableWithGit: Bool
    let renamedFrom: String?
    /// A submodule has no file to discard (it can still be staged and viewed).
    let isSubmodule: Bool
    var canDiscard: Bool { !isSubmodule }
    /// The file's editor buffer has unsaved edits: Discard waits until they are saved or undone.
    var isBufferDirty = false
    /// The Uncommitted scope's checkbox: how much of the file is staged; nil in other scopes.
    var stage: LeoFileStageState?
    /// "2 of 3 hunks staged" under a partly staged row.
    var stageSubtitle: String?

    init(file: LeoChangedFile, hasUncommittedEdits: Bool, commentCount: Int, isViewed: Bool, isUntracked: Bool = false) {
        let path = file.path
        self.path = path
        let location = Self.split(path)
        name = LeoSFTPServerText.sanitized(location.name)
        folder = LeoSFTPServerText.sanitized(location.folder)
        statusLetter = isUntracked ? Self.untrackedLetter : Self.letter(for: file.diff.status)
        isBinary = file.diff.isBinary
        isSubmodule = file.diff.isSubmodule
        additions = file.diff.isBinary ? nil : file.additions
        deletions = file.diff.isBinary ? nil : file.deletions
        areCountsProvisional = file.state == .listed
        self.commentCount = commentCount
        self.hasUncommittedEdits = hasUncommittedEdits
        self.isViewed = isViewed
        // Mirrors LeoKit's addressability rule: a U+FFFD may be a lossy decode of a non-UTF-8 name.
        isUsableWithGit = !path.unicodeScalars.contains("\u{FFFD}")
        renamedFrom = file.diff.oldPath
    }

    static let untrackedLetter = "?"

    static func letter(for status: LeoFileChangeStatus) -> String {
        switch status {
        case .added: "A"
        case .modified: "M"
        case .deleted: "D"
        case .renamed: "R"
        case .copied: "C"
        }
    }

    private static func split(_ path: String) -> (folder: String, name: String) {
        guard let slash = path.lastIndex(of: "/") else { return ("", path) }
        return (String(path[..<slash]), String(path[path.index(after: slash)...]))
    }

    /// The rows for the model's current set, in its order.
    @MainActor static func rows(for model: LeoChangesModel) -> [LeoChangesRowModel] {
        let comments = Dictionary(grouping: model.pendingComments, by: \.path).mapValues(\.count)
        let showsStages = model.scope == .uncommitted
        return model.visibleFiles.map { file in
            var row = LeoChangesRowModel(
                file: file, hasUncommittedEdits: model.hasUncommittedEdits(file.path), commentCount: comments[file.path] ?? 0,
                isViewed: model.isViewed(file.path), isUntracked: model.git.isUntracked(file.path))
            row.isBufferDirty = model.git.isDirty(file.path)
            if showsStages {
                let stage = model.git.stages[file.path] ?? .unstaged
                let count = model.git.hunkCounts[file.path]
                row.stage = stage
                row.stageSubtitle = stage.subtitle(stagedHunks: count?.staged, of: count?.total)
            }
            return row
        }
    }
}

/// "6 files +142 −37 · 2 of 6 viewed".
struct LeoChangesSummary: Equatable {
    var fileCount: Int
    var additions: Int
    var deletions: Int
    var viewedCount: Int

    var text: String { "\(countsText) \u{00B7} \(viewedText)" }
    /// "6 files +142 −37".
    var countsText: String { "\(fileCount) \(fileCount == 1 ? "file" : "files") +\(additions) \u{2212}\(deletions)" }
    var viewedText: String { "\(viewedCount) of \(fileCount) viewed" }

    @MainActor init(model: LeoChangesModel) {
        let totals = model.totals
        self.init(
            fileCount: totals.fileCount, additions: totals.additions, deletions: totals.deletions,
            viewedCount: model.files.filter { model.isViewed($0.path) }.count)
    }

    init(fileCount: Int, additions: Int, deletions: Int, viewedCount: Int) {
        self.fileCount = fileCount
        self.additions = additions
        self.deletions = deletions
        self.viewedCount = viewedCount
    }
}

/// The navigator's footer line.
enum LeoChangesFooter {
    /// "3 files have uncommitted edits"; nil when there are none.
    static func text(uncommittedCount: Int) -> String? {
        guard uncommittedCount > 0 else { return nil }
        return uncommittedCount == 1 ? "1 file has uncommitted edits" : "\(uncommittedCount) files have uncommitted edits"
    }
}
