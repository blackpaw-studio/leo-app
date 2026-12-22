import AppKit
import Combine
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A real repository holding one finished turn: it edited lines 5 and 30 of `a.swift`,
/// added `new.swift` and deleted `gone.swift`.
@MainActor
struct LeoTurnRepo {
    static let base = (1...40).map { "let value\($0) = \($0)" }

    static func text(_ replacing: [Int: String]) -> String {
        base.enumerated().map { replacing[$0.offset + 1] ?? $0.element }.joined(separator: "\n") + "\n"
    }

    /// What `a.swift` holds when the turn ends.
    static let ended = text([5: "let five = 5", 30: "let thirty = 30"])

    let repo: LeoRevertRepo
    let range: LeoTurnRange
    var root: String { repo.root }

    static func make() async throws -> LeoTurnRepo {
        let repo = try await LeoRevertRepo.make()
        try repo.write(text([:]), to: "a.swift")
        try repo.write("old\n", to: "gone.swift")
        _ = try await repo.git(["add", "-A"])
        _ = try await repo.git(["commit", "-q", "-m", "baseline"])
        let baseline = try await repo.git(["rev-parse", "HEAD"]).trimmingCharacters(in: .newlines)
        try repo.write(ended, to: "a.swift")
        try repo.write("added\n", to: "new.swift")
        _ = try await repo.git(["rm", "-q", "gone.swift"])
        _ = try await repo.git(["add", "-A"])
        _ = try await repo.git(["commit", "-q", "-m", "end"])
        let end = try await repo.git(["rev-parse", "HEAD"]).trimmingCharacters(in: .newlines)
        return LeoTurnRepo(repo: repo, range: LeoTurnRange(seq: 1, baseline: baseline, end: end))
    }

    static func source(at root: String) -> LeoGitChangesSource {
        let workspace = LeoGitWorkspace(
            runner: LeoLocalCommandRunner(), directory: root, versionCache: LeoGitVersionCache(), files: LeoFileAccessor.local(),
            sleep: { _ in })
        return LeoGitChangesSource(workspace: workspace, files: LeoFileAccessor.local(), onTransportFailure: {})
    }

    /// The turn's diff view, its documents from `store`. `filesRoot` is where the Files browser is.
    func show(
        _ path: String = "a.swift", store: LeoEditorDocumentStore, filesRoot: String? = nil,
        client: LeoFakeTurnSnapshotsClient = LeoFakeTurnSnapshotsClient(),
        workspace: AnyPublisher<String?, Never> = Just(nil).eraseToAnyPublisher(),
        onDependencies: (LeoDiffViewDependencies) -> Void = { _ in }
    ) async -> LeoDiffViewRig {
        let root = root
        let filesSource = Self.source(at: filesRoot ?? root)
        client.update { $0.list = LeoTurnFixtures.list([], root: root) }
        let rig = LeoDiffViewRig(
            documents: .store(store, makeAccess: { _ in LeoFileAccessor.local() }),
            changesConfigure: {
                $0.source = { filesSource }
                $0.turns = { LeoAgentTurns(client: client, agent: "alfred") }
                $0.turnSource = { Self.source(at: $0 ?? root) }
                $0.workspace = workspace
            },
            configure: { dependencies in
                let model = dependencies.model
                dependencies.texts = { model.activeSource() as? any LeoDiffTextSource }
                onDependencies(dependencies)
            })
        await rig.changes.model.open()
        await rig.changes.model.setScope(.turn(range))
        await rig.controller.load(path: path)
        rig.layOut()
        await rig.controller.settle()
        return rig
    }

    func file(_ name: String = "a.swift") -> LeoEditorFileID { LeoEditorFileID(host: .local, path: root + "/" + name) }
}

@MainActor
struct LeoChangesTurnRevertTests {
    @Test func theTurnsNewSideIsItsEndAndTwoRevertsInARowRestoreTheBaseline() async throws {
        let turn = try await LeoTurnRepo.make()
        defer { turn.repo.cleanup() }
        let rig = await turn.show(store: LeoEditorDocumentStore())
        #expect(rig.controller.newSide?.buffer.text == LeoTurnRepo.ended)
        #expect(rig.controller.newSide?.textView.isEditable == false)
        try #require(rig.controller.hunks.count == 2)

        await rig.controller.revertHunk(at: 0)
        #expect(try turn.repo.read("a.swift") == LeoTurnRepo.text([30: "let thirty = 30"]))
        await rig.controller.revertHunk(at: 1)
        #expect(try turn.repo.read("a.swift") == LeoTurnRepo.text([:]))
        await rig.close()
    }

    @Test func anUnrelatedLaterEditSurvivesTheRevertAndItsUndo() async throws {
        let turn = try await LeoTurnRepo.make()
        defer { turn.repo.cleanup() }
        let later = LeoTurnRepo.text([5: "let five = 5", 18: "let later = 18", 30: "let thirty = 30"])
        try turn.repo.write(later, to: "a.swift")
        let rig = await turn.show(store: LeoEditorDocumentStore())
        #expect(rig.controller.newSide?.buffer.text == LeoTurnRepo.ended, "the turn's version, not today's")

        await rig.controller.revertHunk(at: 0)
        #expect(try turn.repo.read("a.swift") == LeoTurnRepo.text([18: "let later = 18", 30: "let thirty = 30"]))
        try #require(rig.controller.revertNotice == .reverted)

        await rig.controller.undoRevert()
        #expect(try turn.repo.read("a.swift") == later)
        await rig.close()
    }

    /// The agent writes the file while the turn's diff is on screen.
    @Test func anEditMadeAfterTheDiffOpenedSurvivesTheRevert() async throws {
        let turn = try await LeoTurnRepo.make()
        defer { turn.repo.cleanup() }
        let rig = await turn.show(store: LeoEditorDocumentStore())
        try turn.repo.write(LeoTurnRepo.text([5: "let five = 5", 18: "let later = 18", 30: "let thirty = 30"]), to: "a.swift")

        await rig.controller.revertHunk(at: 0)

        #expect(try turn.repo.read("a.swift") == LeoTurnRepo.text([18: "let later = 18", 30: "let thirty = 30"]))
        await rig.close()
    }

    @Test func anOverlappingLaterEditIsRefusedWithNothingWritten() async throws {
        let turn = try await LeoTurnRepo.make()
        defer { turn.repo.cleanup() }
        let later = LeoTurnRepo.text([5: "let five = 500", 30: "let thirty = 30"])
        try turn.repo.write(later, to: "a.swift")
        let rig = await turn.show(store: LeoEditorDocumentStore())

        await rig.controller.revertHunk(at: 0)

        #expect(try turn.repo.read("a.swift") == later)
        #expect(rig.controller.revertNotice == .noLongerApplies)
        await rig.close()
    }

    /// The hunk stays on screen (the turn's diff is fixed); reverting it again writes nothing.
    @Test func aSecondRevertOfTheSameHunkSaysItNoLongerApplies() async throws {
        let turn = try await LeoTurnRepo.make()
        defer { turn.repo.cleanup() }
        let rig = await turn.show(store: LeoEditorDocumentStore())
        await rig.controller.revertHunk(at: 0)
        let reverted = try turn.repo.read("a.swift")
        try #require(rig.controller.hunks.count == 2)

        await rig.controller.revertHunk(at: 0)

        #expect(try turn.repo.read("a.swift") == reverted)
        #expect(rig.controller.revertNotice == .noLongerApplies)
        await rig.close()
    }

    @Test func aDirtyDocumentGetsAnUnsavedUndoableEdit() async throws {
        let turn = try await LeoTurnRepo.make()
        defer { turn.repo.cleanup() }
        let store = LeoEditorDocumentStore()
        let rig = await turn.show(store: store)
        let document = try #require(store.document(for: turn.file()))
        document.buffer.setText("// typed\n" + LeoTurnRepo.ended)
        try #require(document.isDirty)

        await rig.controller.revertHunk(at: 0)

        #expect(document.buffer.text == "// typed\n" + LeoTurnRepo.text([30: "let thirty = 30"]))
        #expect(try turn.repo.read("a.swift") == LeoTurnRepo.ended, "nothing saved")
        // The turn's diff is fixed and can't show the edit, so the notice has to.
        #expect(rig.controller.revertNotice?.text == "Reverted in the editor, not saved")
        #expect(rig.controller.revertNotice?.actionTitle == "Open in Editor")
        document.buffer.undoManager.undo()
        #expect(document.buffer.text == "// typed\n" + LeoTurnRepo.ended)
        #expect(rig.controller.revertNotice == nil, "nothing is reverted any more")
        await rig.close()
    }

    /// Another worktree shares the commits, so its diff reads fine: the write must not land there.
    @Test func withFilesOnAnotherWorktreeTheWriteStillGoesToTheTurnsRoot() async throws {
        let turn = try await LeoTurnRepo.make()
        let other = LeoExecTestSupport.realPath(try LeoExecTestSupport.temporaryDirectory()) + "/tree"
        defer {
            turn.repo.cleanup()
            try? FileManager.default.removeItem(atPath: (other as NSString).deletingLastPathComponent)
        }
        _ = try await turn.repo.git(["worktree", "add", "-q", "--detach", other])
        let rig = await turn.show(store: LeoEditorDocumentStore(), filesRoot: other)

        await rig.controller.revertHunk(at: 0)

        #expect(try turn.repo.read("a.swift") == LeoTurnRepo.text([30: "let thirty = 30"]))
        #expect(try String(contentsOfFile: other + "/a.swift", encoding: .utf8) == LeoTurnRepo.ended)
        #expect(rig.changes.model.pathRoot == turn.root, "Open in Editor resolves there too")
        await rig.close()
    }

    /// Both worktrees hold the turn's commits, so the old one would still read after the agent left.
    @Test func afterTheAgentMovesRevertWritesInTheNewWorktree() async throws {
        let turn = try await LeoTurnRepo.make()
        let other = LeoExecTestSupport.realPath(try LeoExecTestSupport.temporaryDirectory()) + "/tree"
        defer {
            turn.repo.cleanup()
            try? FileManager.default.removeItem(atPath: (other as NSString).deletingLastPathComponent)
        }
        _ = try await turn.repo.git(["worktree", "add", "-q", "--detach", other])
        let client = LeoFakeTurnSnapshotsClient()
        let workspace = CurrentValueSubject<String?, Never>(turn.root)
        var dependencies: LeoDiffViewDependencies?
        let rig = await turn.show(
            store: LeoEditorDocumentStore(), client: client, workspace: workspace.eraseToAnyPublisher(),
            onDependencies: { dependencies = $0 })
        // The tab's own diff, which is what reloads one left on "Loading…".
        let host = LeoChangesDiffHostViewController(dependencies: try #require(dependencies))
        func shows(_ root: String) async -> Bool {
            // Each settle awaits the git it started; the host follows the model a main-queue turn later.
            for _ in 0..<100 where host.diff.content?.heldDocument?.fileID.path != root + "/a.swift" {
                await rig.changes.model.settle()
                await withCheckedContinuation { continuation in DispatchQueue.main.async { continuation.resume() } }
                await host.diff.settle()
            }
            return host.diff.content?.heldDocument?.fileID.path == root + "/a.swift"
        }
        try #require(await shows(turn.root))

        client.update { $0.list = LeoTurnFixtures.list([], root: other) }
        workspace.send(other)
        try #require(await shows(other))
        await host.diff.revertHunk(at: 0)

        #expect(try turn.repo.read("a.swift") == LeoTurnRepo.ended, "the old worktree is left alone")
        #expect(try String(contentsOfFile: other + "/a.swift", encoding: .utf8) == LeoTurnRepo.text([30: "let thirty = 30"]))
        await host.close()
        await rig.close()
    }

    /// The tab was opened through a symlinked folder (/tmp, a symlinked ~/code); git names the root resolved.
    @Test func revertGoesIntoTheUnsavedTabOpenedThroughASymlink() async throws {
        let turn = try await LeoTurnRepo.make()
        let link = try LeoExecTestSupport.temporaryDirectory().appendingPathComponent("link").path
        defer {
            turn.repo.cleanup()
            try? FileManager.default.removeItem(atPath: (link as NSString).deletingLastPathComponent)
        }
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: turn.root)
        let store = LeoEditorDocumentStore()
        let linked = LeoEditorFileID(host: .local, path: link + "/a.swift")
        let tab = try await store.acquire(linked) {
            try await LeoEditorDocument.open(linked, access: LeoFileAccessor.local(), policy: .default)
        }
        tab.buffer.setText("// typed\n" + LeoTurnRepo.ended)
        let rig = await turn.show(store: store)

        await rig.controller.revertHunk(at: 0)

        // What Undo Turn's unsaved gate asks.
        let unsaved = await store.unsavedPaths(under: turn.root, host: .local, makeAccess: { _ in LeoFileAccessor.local() })
        #expect(unsaved == ["a.swift"])
        #expect(store.documents.count == 1, "one buffer for the file")
        #expect(tab.buffer.text == "// typed\n" + LeoTurnRepo.text([30: "let thirty = 30"]))
        #expect(try turn.repo.read("a.swift") == LeoTurnRepo.ended, "nothing saved")
        await rig.close()
    }

    @Test func aDeletedFileHasNothingToRevertInto() async throws {
        let turn = try await LeoTurnRepo.make()
        defer { turn.repo.cleanup() }
        let store = LeoEditorDocumentStore()
        let rig = await turn.show("gone.swift", store: store)

        #expect(rig.controller.revertState(at: 0) == (true, LeoHunkActions.noWorkingFileReason))
        #expect(store.documents.isEmpty)
        await rig.close()
    }

    @Test func theWorkingFileIsReleasedOnAnotherFileAScopeChangeAndClose() async throws {
        let turn = try await LeoTurnRepo.make()
        defer { turn.repo.cleanup() }
        let store = LeoEditorDocumentStore()
        let rig = await turn.show(store: store)
        #expect(store.documents.map(\.fileID) == [turn.file()])

        await rig.controller.load(path: "new.swift")
        await leoWaitUntil { store.document(for: turn.file()) == nil }
        #expect(store.documents.map(\.fileID) == [turn.file("new.swift")])

        await rig.changes.model.setScope(.allChanges)
        await rig.controller.load(path: "a.swift")
        await leoWaitUntil { store.document(for: turn.file("new.swift")) == nil }
        #expect(store.document(for: turn.file("new.swift")) == nil)

        await rig.changes.model.setScope(.turn(turn.range))
        await rig.controller.load(path: "a.swift")
        await rig.close()
        await leoWaitUntil { store.documents.isEmpty }
        #expect(store.documents.isEmpty)
    }
}
