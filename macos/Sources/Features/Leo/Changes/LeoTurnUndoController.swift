import Foundation
import LeoKit

/// What the undo confirmation lists.
struct LeoTurnUndoPrompt: Equatable {
    let seq: Int
    let fileCount: Int
    /// Every path the undo writes or removes: both names for a rename.
    let paths: [String]
}

/// What an Undo or Redo came to.
enum LeoTurnChangeOutcome: Equatable {
    case done
    /// Not offered right now, or the user said no: nothing was asked of the daemon.
    case cancelled
    /// Nothing was written, for this reason.
    case refused(String)
    /// These paths changed since the turn ended: nothing was written.
    case drifted([String])
    /// The restore failed midway: these weren't restored.
    case partial(paths: [String], canRedo: Bool)
}

/// Undo Turn and Redo for one row's review: when they are offered, what is checked first and what
/// each answer comes to. The daemon does the writing.
@MainActor final class LeoTurnUndoController: ObservableObject {
    /// An Undo or Redo is being asked about or is running.
    @Published private(set) var isBusy = false

    private weak var model: LeoChangesModel?
    private let dependencies: LeoChangesDependencies

    init(dependencies: LeoChangesDependencies) {
        self.dependencies = dependencies
    }

    func attach(to model: LeoChangesModel) { self.model = model }

    /// The turn is the newest one not undone, its diff is what is shown, and nothing else is writing.
    func canUndo(_ seq: Int) -> Bool {
        !isBusy && isOpenToChange(seq) { $0.undoable }
    }

    func canRedo(_ seq: Int) -> Bool {
        !isBusy && isOpenToChange(seq) { $0.redoable }
    }

    func undo(_ seq: Int, confirm: (LeoTurnUndoPrompt) async -> Bool) async -> LeoTurnChangeOutcome {
        guard canUndo(seq), let turns = dependencies.turns(), let files = model?.files else { return .cancelled }
        if hasUnsavedEdits(files) { return .refused(LeoHunkActions.saveOrUndoFirstReason) }
        isBusy = true
        defer { isBusy = false }
        guard await confirm(Self.prompt(seq, files: files)) else { return .cancelled }
        // The question may have been up for a while: the agent may work again, or a tab be edited.
        guard isOpenToChange(seq, { $0.undoable }) else { return .cancelled }
        if hasUnsavedEdits(files) { return .refused(LeoHunkActions.saveOrUndoFirstReason) }
        return await run(seq) { try await turns.undo(seq) }
    }

    func redo(_ seq: Int) async -> LeoTurnChangeOutcome {
        guard canRedo(seq), let turns = dependencies.turns(), let files = model?.files else { return .cancelled }
        if hasUnsavedEdits(files) { return .refused(LeoHunkActions.saveOrUndoFirstReason) }
        isBusy = true
        defer { isBusy = false }
        return await run(seq) { try await turns.redo(seq) }
    }

    /// The gates Undo and Redo share. The loaded diff names the turn's paths, which the unsaved-edit
    /// check needs; the agent's state is checked here too, since the list lags behind it.
    private func isOpenToChange(_ seq: Int, _ allows: (LeoTurnSnapshot) -> Bool) -> Bool {
        guard let model, model.shownTurn?.seq == seq, model.changeSet?.scope == model.scope,
            !model.isOffline, !model.isAgentWorking, let turn = model.turnList?.turn(seq: seq)
        else { return false }
        return allows(turn)
    }

    private func hasUnsavedEdits(_ files: [LeoChangedFile]) -> Bool {
        guard let root = model?.turnRoot else { return false }
        return Self.paths(files).contains { path in
            dependencies.isDirty(LeoEditorFileID(host: dependencies.host, path: (root as NSString).appendingPathComponent(path)))
        }
    }

    private static func paths(_ files: [LeoChangedFile]) -> [String] {
        files.flatMap { file in (file.diff.oldPath.map { [$0] } ?? []) + [file.path] }
    }

    private static func prompt(_ seq: Int, files: [LeoChangedFile]) -> LeoTurnUndoPrompt {
        LeoTurnUndoPrompt(seq: seq, fileCount: files.count, paths: paths(files))
    }

    /// Sends the request. Whatever came of it, a timeout included, the daemon may have written: the
    /// list and the badges are read again.
    private func run(_ seq: Int, _ request: () async throws -> LeoTurnSnapshot) async -> LeoTurnChangeOutcome {
        var failure: Error?
        do { _ = try await request() } catch { failure = error }
        await model?.turnFilesMayHaveChanged()
        switch failure {
        case nil: return .done
        case LeoTurnError.drifted(let paths)?: return .drifted(paths)
        case LeoTurnError.partial(let paths)?:
            return .partial(paths: paths, canRedo: model?.turnList?.turn(seq: seq)?.redoable == true)
        case let error?: return .refused(error.localizedDescription)
        }
    }
}
