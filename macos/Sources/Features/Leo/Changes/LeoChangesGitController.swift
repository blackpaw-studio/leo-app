import Combine
import Foundation
import LeoKit

/// The light git of one row's review (07): what each file has staged, Stage and Unstage of a hunk
/// or a file, Stage All, Discard and the commit form. It changes the user's repository, so every
/// action re-reads what it acts on first and refuses rather than guess: a hunk the file moved out
/// from, a hunk the patch builder can't take alone, a buffer with unsaved edits, a lossy name.
/// Each finished action refreshes the review.
@MainActor final class LeoChangesGitController: ObservableObject {
    struct HunkCount: Equatable, Sendable {
        var staged: Int
        var total: Int
    }

    /// What Discard asks before it runs.
    struct DiscardPrompt: Equatable {
        var title: String
        var message: String
    }

    static let busyReason = "Git is busy (index.lock). Try again"
    static let changedSinceShownReason = "This file changed since it was shown. Look again, then try again"
    static let cantStageAloneReason = "Can\u{2019}t stage this hunk on its own"
    static let cantUnstageAloneReason = "Can\u{2019}t unstage this hunk on its own"
    static let nothingToStageReason = "Nothing in this hunk is left to stage"
    static let nothingToUnstageReason = "Nothing in this hunk is staged"
    static let someFilesChangedReason = "Some files changed; try again"
    static let indexChangedReason = "The index changed since this was shown"
    static let countingReason = "Counting what\u{2019}s staged\u{2026}"
    static let cantCheckStagedReason = "Couldn\u{2019}t check what\u{2019}s staged. Try again"

    /// How much of each file is staged, from the last status probe.
    @Published private(set) var stages: [String: LeoFileStageState] = [:]
    /// Staged hunks of partly staged files, once worked out.
    @Published private(set) var hunkCounts: [String: HunkCount] = [:]
    /// A git action is running: the controls that start another are disabled.
    @Published private(set) var isBusy = false
    /// Why the last action didn't happen; cleared by the next one.
    @Published private(set) var actionError: String?
    /// The tail of a failed commit's output (a hook said no), for the sheet.
    @Published private(set) var commitFailure: String?
    @Published var summary = ""
    @Published var details = ""
    /// Moves whenever the index or HEAD may have changed, so views that show index-based state reload it.
    @Published private(set) var indexRevision = 0

    private let dependencies: LeoChangesDependencies
    private weak var model: LeoChangesModel?
    private var modes: [String: LeoGitFileModes] = [:]
    private var untracked: Set<String> = []
    private var countTask: Task<Void, Never>?
    /// The index revision the hunk counts were last worked out for.
    private var countedRevision = -1
    /// HEAD and the status entries the last probe saw: any change may have moved the index.
    private var lastSignature: [String] = []
    /// The index's signature, read just before the probe the scope line counts; nil until read.
    private var shownIndex: String?

    init(dependencies: LeoChangesDependencies) {
        self.dependencies = dependencies
    }

    func attach(to model: LeoChangesModel) { self.model = model }

    var machineName: String { LeoAgentMachineID.name(for: dependencies.host) }

    /// git status lists the file as untracked (its row says "?", not "A").
    func isUntracked(_ path: String) -> Bool { untracked.contains(path) }

    // MARK: Inputs from the model

    /// A status probe landed. A change in any entry or in HEAD may have moved the index, so the
    /// hunk counts are dropped (they are counted again when diffs land) and index readers reload.
    func receive(_ probe: LeoChangesProbe, indexSignature: String? = nil) {
        shownIndex = indexSignature
        if stages != probe.stages { stages = probe.stages }
        modes = probe.modes
        untracked = probe.untracked
        let signature = [probe.head ?? ""] + probe.entries
        guard signature != lastSignature else { return }
        lastSignature = signature
        indexRevision += 1
        // The old counts stay until the new ones are in (the scope line would flicker between
        // "part of 1 file" and "2 hunks" on every poll); a file no longer partly staged has none.
        let partly = hunkCounts.filter { probe.stages[$0.key] == .partly }
        if partly.count != hunkCounts.count { hunkCounts = partly }
    }

    /// Diffs landed (`paths` were loaded): the staged hunks of partly staged files are counted
    /// again, in the background, from fresh HEAD, index and working-tree texts.
    func diffsLoaded(_ paths: [String]) {
        guard let model, model.scope == .uncommitted, let set = model.changeSet else { return }
        guard model.effectiveScope == .uncommitted, !model.hideWhitespace, let actions = actions() else {
            // The shown hunks aren't git's (or git can't be asked): no count will come, and none is shown.
            if !hunkCounts.isEmpty { hunkCounts = [:] }
            countedRevision = indexRevision
            return
        }
        let reloaded = Set(paths)
        let needsRecount = countedRevision != indexRevision
        let targets = set.files.filter { file in
            stages[file.path] == .partly && file.state == .loaded && !file.diff.hunks.isEmpty && file.diff.isValidUTF8
                && !Self.isLossy(file.diff) && (needsRecount || reloaded.contains(file.path) || hunkCounts[file.path] == nil)
        }
        guard !targets.isEmpty else {
            // Nothing to count, once every partly staged file's diff is in (until then, it is still coming).
            let waiting = set.files.contains { stages[$0.path] == .partly && $0.state == .listed }
            if !waiting { countedRevision = indexRevision }
            return
        }
        countTask?.cancel()
        let revision = indexRevision
        countTask = Task { [weak self] in
            for file in targets {
                guard !Task.isCancelled else { return }
                let count = try? await Self.count(file, in: set, actions: actions)
                guard let self, !Task.isCancelled, revision == indexRevision else { return }
                if let count { hunkCounts[file.path] = count }
            }
            guard let self, !Task.isCancelled, revision == indexRevision else { return }
            countedRevision = revision
        }
    }

    /// Waits for the hunk count in flight.
    func settle() async { await countTask?.value }

    private nonisolated static func count(_ file: LeoChangedFile, in set: LeoChangeSet, actions: any LeoChangesGitActions) async throws -> HunkCount? {
        let (head, index) = try await actions.headAndIndex(file.diff, in: set)
        guard let headText = text(head), let indexText = text(index), let worktree = try await actions.worktreeText(file.path) else { return nil }
        let hunks = file.diff.hunks
        return await Task.detached(priority: .utility) {
            let states = hunks.map { (try? LeoHunkClassifier.stageState(hunk: $0, head: headText, index: indexText, worktree: worktree)) ?? .partly }
            return HunkCount(staged: states.filter { $0 == .staged }.count, total: states.count)
        }.value
    }

    /// A blob as text: a file the revision lacks is empty; one that isn't UTF-8 can't be compared.
    private nonisolated static func text(_ blob: LeoFileBlob) -> String? {
        switch blob {
        case .absent: ""
        case .text(let text): text
        case .undecodable: nil
        }
    }

    // MARK: Hunk actions

    /// Stages the shown hunk: git's fresh index → worktree diff, narrowed to the hunk's changed
    /// lines. Refused when the file moved since the hunk was drawn, when nothing in it is left
    /// to stage, or when the patch builder can't take it alone (never the whole file instead).
    func stageHunk(_ hunk: LeoHunk, path: String) async {
        await act(path: path, needs: .hunk) { actions, set, file in
            guard let fresh = try await actions.indexToWorktree(file, isUntracked: self.untracked.contains(path), in: set) else {
                throw Refusal(Self.nothingToStageReason)
            }
            guard LeoHunkGuard.newSideMatches(hunk, indexToWorktree: fresh) else { throw Refusal(Self.changedSinceShownReason) }
            let within = LeoPatchBuilder.changedRange(of: hunk, side: .new)
            guard Self.hasChange(in: fresh.hunks, side: .new, within: within) else { throw Refusal(Self.nothingToStageReason) }
            guard let patch = LeoPatchBuilder.stagePatch(indexToWorktree: fresh, within: within) else {
                throw Refusal(Self.cantStageAloneReason)
            }
            try await actions.stage(patch: patch)
            return nil
        }
    }

    /// Unstages the shown (HEAD → worktree) hunk: the HEAD → index changes over its HEAD lines,
    /// from fresh blobs, applied in reverse. Refused when HEAD moved under the hunk.
    func unstageHunk(_ hunk: LeoHunk, path: String) async {
        await act(path: path, needs: .hunk) { actions, set, file in
            let (head, index) = try await actions.headAndIndex(file.diff, in: set)
            guard case let headText? = Self.optionalText(head), case let indexText? = Self.optionalText(index) else {
                throw Refusal(Self.cantUnstageAloneReason)
            }
            guard LeoHunkGuard.oldSideMatches(hunk, text: headText ?? "") else { throw Refusal(Self.changedSinceShownReason) }
            let within = LeoPatchBuilder.changedRange(of: hunk, side: .old)
            let staged: [LeoHunk] = if case .hunks(let hunks)? = try? LeoHunkBuilder.hunks(old: headText ?? "", new: indexText ?? "") { hunks } else { [] }
            guard Self.hasChange(in: staged, side: .old, within: within) else { throw Refusal(Self.nothingToUnstageReason) }
            let mode = headText == nil ? self.modes[path]?.index : indexText == nil ? self.modes[path]?.head : nil
            guard let patch = LeoPatchBuilder.unstagePatch(
                path: file.path, oldPath: file.diff.oldPath, head: headText, index: indexText, mode: mode, within: within)
            else { throw Refusal(Self.cantUnstageAloneReason) }
            try await actions.unstage(patch: patch)
            return nil
        }
    }

    /// `.absent` → `.some(nil)` (the revision lacks the file), text → `.some(text)`, undecodable → nil.
    private static func optionalText(_ blob: LeoFileBlob) -> String?? {
        switch blob {
        case .absent: .some(nil)
        case .text(let text): .some(text)
        case .undecodable: nil
        }
    }

    /// Whether any change of `hunks` on `side` falls inside `within` (1-based, half-open; an
    /// empty range is the gap after its bound). A line of `side` counts by its number; a line of
    /// the other side by the gap it sits in, edges included, as the patch builder counts it.
    nonisolated static func hasChange(in hunks: [LeoHunk], side: LeoPatchSide, within: Range<Int>) -> Bool {
        let gaps = within.isEmpty ? within.lowerBound...within.lowerBound : (within.lowerBound - 1)...(within.upperBound - 1)
        for hunk in hunks {
            var before = (side == .new ? hunk.newStart : hunk.oldStart) - 1
            if (side == .new ? hunk.newCount : hunk.oldCount) == 0 { before += 1 }
            for line in hunk.lines {
                let own: LeoHunkLine.Kind = side == .new ? .added : .removed
                let other: LeoHunkLine.Kind = side == .new ? .removed : .added
                switch line.kind {
                case own:
                    if within.contains(before + 1) { return true }
                    before += 1
                case other:
                    if gaps.contains(before) { return true }
                case .context: before += 1
                default: break
                }
            }
        }
        return false
    }

    // MARK: File actions

    /// The row's checkbox: an unstaged or partly staged file is staged whole; a staged one unstaged.
    func toggle(_ path: String) async {
        await act(path: path, needs: .file) { actions, _, file in
            try await self.wholeFiles([file], (self.stages[path] ?? .unstaged).toggleAction, actions: actions)
            return nil
        }
    }

    /// Stages every file not yet fully staged in one command, except those git can't be told
    /// about (lossy names) and those with unsaved edits, which it says it left.
    func stageAll() async {
        guard let model, model.scope == .uncommitted else { return }
        if let reason = offlineReason() { return actionError = reason }
        let candidates = model.files.filter { stages[$0.path] != .staged && !Self.isLossy($0.diff) }
        let dirty = candidates.filter { isDirty($0.path) }
        let staging = candidates.filter { !isDirty($0.path) }
        let note = Self.unsavedNote(dirty.map { ($0.path as NSString).lastPathComponent })
        guard !staging.isEmpty else { return actionError = note }
        await run {
            try await self.wholeFiles(staging, .stage, actions: $0)
            return note
        }
    }

    /// Unstages every file with anything staged in one command, except lossy names git can't be told about.
    func unstageAll() async {
        guard let model, model.scope == .uncommitted else { return }
        if let reason = offlineReason() { return actionError = reason }
        let staged = model.files.filter { (stages[$0.path] ?? .unstaged) != .unstaged && !Self.isLossy($0.diff) }
        guard !staged.isEmpty else { return }
        await run {
            try await self.wholeFiles(staged, .unstage, actions: $0)
            return nil
        }
    }

    /// Stages or unstages whole files in one command. git refuses the whole command over one path
    /// it can't find (a file deleted since the list was read), so on a refusal status is read
    /// again, the files it no longer lists are dropped and the rest tried once more. A second
    /// refusal says `someFilesChangedReason`, never git's own words.
    private func wholeFiles(_ files: [LeoChangedFile], _ toggle: LeoFileStageState.Toggle, actions: any LeoChangesGitActions) async throws {
        func apply(_ files: [LeoChangedFile]) async throws {
            let paths = files.flatMap(Self.paths(of:))
            switch toggle {
            case .stage: try await actions.stageFiles(paths)
            case .unstage: try await actions.unstageFiles(paths)
            }
        }
        do {
            return try await apply(files)
        } catch LeoGitError.failed {
            // Probed again below.
        }
        guard let source = model?.dependencies.source() else { throw Refusal(Self.someFilesChangedReason) }
        let listed = try await source.probe(skipping: []).stages
        let remaining = files.filter { listed[$0.path] != nil }
        guard !remaining.isEmpty else { return }
        do {
            try await apply(remaining)
        } catch LeoGitError.failed {
            throw Refusal(Self.someFilesChangedReason)
        }
    }

    /// The files Leo can stage: every listed file but those with lossy names.
    private var stageableFiles: [LeoChangedFile] { model?.files.filter { !Self.isLossy($0.diff) } ?? [] }

    /// The Changes header's checkbox over the files Leo can stage: every one staged, none, or
    /// some; nil when there are none. A lossy name is left out: it could never be staged from
    /// here, so it would hold the box at "some" for good.
    var overallStage: LeoFileStageState? {
        let files = stageableFiles
        guard !files.isEmpty else { return nil }
        let states = Set(files.map { stages[$0.path] ?? .unstaged })
        return states.count == 1 ? states.first : .partly
    }

    /// "2 files can't be staged from Leo", under the header; nil when every listed file can be.
    var unstageableNote: String? {
        let count = (model?.files.count ?? 0) - stageableFiles.count
        switch count {
        case ...0: return nil
        case 1: return "1 file can\u{2019}t be staged from Leo"
        default: return "\(count) files can\u{2019}t be staged from Leo"
        }
    }

    /// The header's checkbox: everything staged unstages it all; anything less stages the rest.
    func toggleAll() async {
        if overallStage == .staged { await unstageAll() } else { await stageAll() }
    }

    /// Discard's question, worded for the file: what it loses, where, and that it can't be undone.
    /// The counts are the list's; `discard` asks with fresh ones.
    func discardPrompt(for path: String) -> DiscardPrompt? {
        guard let file = model?.files.first(where: { $0.path == path }) else { return nil }
        return discardPrompt(for: path, additions: file.additions, deletions: file.deletions)
    }

    private func discardPrompt(for path: String, additions: Int?, deletions: Int?) -> DiscardPrompt {
        let name = (path as NSString).lastPathComponent
        let agent = dependencies.session.agent
        let lines = Self.lineCounts(additions: additions, deletions: deletions)
        let message = untracked.contains(path)
            ? "This deletes \(name) from the working copy on \(machineName), including \(agent)\u{2019}s edits to it. It was never committed, so you can\u{2019}t undo this."
            : "This removes \(lines) from the working copy on \(machineName), including \(agent)\u{2019}s edits since the last commit. You can\u{2019}t undo this."
        return DiscardPrompt(title: "Discard changes to \(name)?", message: message)
    }

    /// Throws away the file's staged and unstaged changes (an untracked file is deleted), after
    /// `confirm` says yes. Nothing runs without the question. The question counts what git has
    /// now and records git's fingerprint of the file; if the file moves before the answer (the
    /// agent edits again), Discard is refused with `changedSinceShownReason` rather than asked
    /// again, and the refresh that follows shows the new counts for the next try.
    func discard(_ path: String, confirm: (DiscardPrompt) async -> Bool) async {
        guard !isBusy else { return }
        if let reason = refusal(path: path, needs: .discard) { return actionError = reason }
        guard let set = model?.changeSet, let file = set.files.first(where: { $0.path == path }), let actions = actions() else { return }
        let preview: LeoDiscardPreview
        do { preview = try await actions.discardPreview(file, in: set) } catch { return report(error) }
        guard await confirm(discardPrompt(for: path, additions: preview.additions, deletions: preview.deletions)) else { return }
        await run {
            do {
                try await $0.discard(path: path, oldPath: file.diff.oldPath, expecting: preview.fingerprint)
            } catch LeoGitError.changedSinceShown {
                throw Refusal(Self.changedSinceShownReason)
            }
            return nil
        }
    }

    // MARK: Commit

    /// Whether the hunk counts were worked out for the index as it is now. `hunkCounts` itself stays
    /// across an index change (the row subtitles would flicker); the commit line and guard don't use it
    /// until this holds.
    var isCountCurrent: Bool { countedRevision == indexRevision }

    /// What the index holds, from status: whole files, and the counted hunks of partly staged ones.
    /// A count from an older index is not a count: the file reads as partly staged until it is redone.
    var staged: LeoCommitForm.Staged {
        let counts = isCountCurrent ? hunkCounts : [:]
        return LeoCommitForm.Staged(rows: stages.map { LeoCommitForm.Staged.Row(state: $0.value, stagedHunks: counts[$0.key]?.staged) })
    }

    /// A partly staged file is waiting for its hunks to be counted for the current index.
    private var isCounting: Bool { !isCountCurrent && stages.values.contains(.partly) }

    private var head: LeoChangeHeadState { model?.changeSet?.head ?? .unborn }

    var commitDisabledReason: String? {
        let reason = LeoCommitForm.disabledReason(
            summary: summary, staged: staged, head: head, offlineMachine: offlineReason().map { _ in machineName })
        // The count is the one reason that passes by itself; every other one outranks it.
        return reason ?? (isCounting ? Self.countingReason : nil)
    }

    var commitScopeLine: String { LeoCommitForm.scopeLine(staged: staged, head: head) }

    var workingNote: String? {
        guard model?.isAgentWorking == true else { return nil }
        return "\(dependencies.session.agent) is still working; its next edits won\u{2019}t be in this commit"
    }

    /// Commits the index with the form's message. The form clears on success; on failure the
    /// message stays, and a hook's output goes to the sheet. It never records more than the
    /// scope line said: an index that moved since that line's probe is refused with
    /// `indexChangedReason`, and the refresh that follows shows what is staged now.
    func commit() async {
        guard !isBusy, commitDisabledReason == nil, let message = LeoCommitForm.message(summary: summary, description: details) else { return }
        await run {
            guard let expected = self.shownIndex else { throw Refusal(Self.cantCheckStagedReason) }
            do {
                try await $0.commit(message: message, expectingIndex: expected)
            } catch LeoGitError.changedSinceShown {
                throw Refusal(Self.indexChangedReason)
            }
            self.summary = ""
            self.details = ""
            return nil
        }
    }

    func dismissCommitFailure() { commitFailure = nil }
    func dismissError() { actionError = nil }

    // MARK: Running

    private struct Refusal: Error {
        let reason: String
        init(_ reason: String) { self.reason = reason }
    }

    private enum Need { case hunk, file, discard }

    /// Runs a hunk or file action on the current set's `path`, after the checks every write needs.
    private func act(
        path: String, needs: Need,
        _ body: @escaping (any LeoChangesGitActions, LeoChangeSet, LeoChangedFile) async throws -> String?
    ) async {
        if let reason = refusal(path: path, needs: needs) { return actionError = reason }
        guard let set = model?.changeSet, let file = set.files.first(where: { $0.path == path }) else {
            return actionError = Self.changedSinceShownReason
        }
        await run { try await body($0, set, file) }
    }

    /// One git action at a time: clears the last error, runs, reports, then refreshes the review
    /// (whatever happened, the index may have moved and the shown diff may be stale).
    private func run(_ body: (any LeoChangesGitActions) async throws -> String?) async {
        guard !isBusy else { return }
        guard let actions = actions() else { return actionError = LeoHunkActions.offlineReason(machineName) }
        isBusy = true
        actionError = nil
        var note: String?
        do { note = try await body(actions) } catch { report(error) }
        if note != nil { actionError = note }
        indexRevision += 1
        await model?.refresh(.manual)
        isBusy = false
    }

    private func report(_ error: Error) {
        switch error {
        case let refusal as Refusal: actionError = refusal.reason
        case LeoGitError.indexLocked: actionError = Self.busyReason
        case LeoGitError.commitFailed(_, let output): commitFailure = output.isEmpty ? "git commit failed and printed nothing." : output
        case LeoGitError.unaddressablePath: actionError = LeoHunkActions.lossyPathReason
        case LeoGitError.changedSinceShown: actionError = Self.changedSinceShownReason
        case LeoGitError.command: actionError = LeoHunkActions.offlineReason(machineName)
        default: actionError = LeoChangesModel.describe(error)
        }
    }

    /// Why `path` can't be written to now, if it can't.
    private func refusal(path: String, needs: Need) -> String? {
        if let reason = offlineReason() { return reason }
        let file = model?.files.first { $0.path == path }
        if path.unicodeScalars.contains("\u{FFFD}") || file.map { Self.isLossy($0.diff) } == true { return LeoHunkActions.lossyPathReason }
        if needs == .hunk, model?.hideWhitespace == true { return LeoHunkActions.hideWhitespaceReason }
        if needs == .discard { return LeoHunkActions.discardReason(isLossyPath: false, isBufferDirty: isDirty(path)) }
        if isDirty(path) { return LeoHunkActions.saveToStageReason }
        return nil
    }

    private func offlineReason() -> String? {
        guard model?.isOffline != true, actions() != nil else { return LeoHunkActions.offlineReason(machineName) }
        return nil
    }

    private func actions() -> (any LeoChangesGitActions)? {
        model?.dependencies.source() as? any LeoChangesGitActions
    }

    /// Whether `path`'s buffer has unsaved edits.
    func isDirty(_ path: String) -> Bool {
        guard let root = model?.root else { return false }
        return dependencies.isDirty(LeoEditorFileID(host: dependencies.host, path: (root as NSString).appendingPathComponent(path)))
    }

    private static func isLossy(_ diff: LeoFileDiff) -> Bool {
        diff.path.unicodeScalars.contains("\u{FFFD}") || diff.oldPath?.unicodeScalars.contains("\u{FFFD}") == true
    }

    /// The paths a whole-file stage names: a rename's old name too, so its removal goes in with it.
    private static func paths(of file: LeoChangedFile) -> [String] {
        [file.diff.oldPath, file.path].compactMap { $0 }.reduce(into: []) { if !$0.contains($1) { $0.append($1) } }
    }

    /// "21 added and 9 removed lines", "3 added lines", or "the file's changes" when uncounted.
    private static func lineCounts(additions: Int?, deletions: Int?) -> String {
        let added = additions ?? 0
        let removed = deletions ?? 0
        guard additions != nil || deletions != nil, added + removed > 0 else { return "this file\u{2019}s changes" }
        func noun(_ count: Int) -> String { count == 1 ? "line" : "lines" }
        if removed == 0 { return "\(added) added \(noun(added))" }
        if added == 0 { return "\(removed) removed \(noun(removed))" }
        return "\(added) added and \(removed) removed \(noun(removed))"
    }

    private static func unsavedNote(_ names: [String]) -> String? {
        switch names.count {
        case 0: nil
        case 1: "\(names[0]) has unsaved edits. Save to stage"
        default: "\(names.count) files have unsaved edits. Save to stage them"
        }
    }
}
