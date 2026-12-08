import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Save Merge (agent-edit spec, plan decision 6): the result is written over
/// exactly the agent's version the conflict showed, and only then becomes
/// the buffer and its base. A newer change refuses it, buffer untouched;
/// offline, the result is adopted unsaved on the agent's version, pending.
/// Every external change alters the file's size, since SFTP v3 mtimes are
/// whole seconds.
@MainActor
@Suite(.hostOnly, LeoSSHEndToEnd.trait)
struct LeoEditorDocumentMergeTests {
    private static let remote = LeoHostID.remote("devbox")

    private func open(_ path: String, _ access: any LeoFileAccess, host: LeoHostID = .local) async throws -> LeoEditorDocument {
        try await LeoEditorDocument.open(LeoEditorFileID(host: host, path: path), access: access, policy: .default)
    }

    /// A keystroke: one undoable edit, as typing makes.
    private func type(_ text: String, into document: LeoEditorDocument) {
        document.buffer.replaceUndoably(with: text, actionName: "Typing")
    }

    /// Acceptance 3: Save Merge writes exactly the result, which becomes the
    /// buffer (one undoable edit: Undo brings yours back, unsaved) and the base.
    @Test(arguments: LeoFileBackendKind.allCases)
    func saveMergeWritesExactResultAndBecomesBase(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let path = try sandbox.file("a.txt", "one\ntwo\nthree\n")
            let document = try await open(path, access)
            type("ONE\ntwo\nthree\n", into: document)
            try sandbox.file("a.txt", "one\ntwo\nthree\nfour, the agent's\n")
            #expect(await document.checkDisk() == .conflict)
            let result = "ONE\ntwo\nthree\nfour, the agent's\n"

            #expect(await document.saveMerge(result) == .saved)

            #expect(try sandbox.contents("a.txt") == result)
            #expect(document.text == result)
            #expect(!document.isDirty)
            #expect(document.diskState == .inSync)
            #expect(document.baseText == result)
            #expect(document.baseVersion == (try await access.stat(path)).version)
            #expect(!document.isPendingSave)
            document.buffer.undoManager.undo()
            #expect(document.text == "ONE\ntwo\nthree\n")
            #expect(document.isDirty)
        }
    }

    /// The agent wrote again after the conflict was shown: nothing is
    /// written, the buffer is untouched, and the conflict now shows the
    /// newer version (the resolve view's Update recomputes from it).
    @Test(arguments: LeoFileBackendKind.allCases)
    func saveMergeAgainstNewerVersionConflictsBufferUntouched(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let path = try sandbox.file("a.txt", "one\n")
            let document = try await open(path, access)
            type("mine\n", into: document)
            try sandbox.file("a.txt", "one\ntheirs\n")
            #expect(await document.checkDisk() == .conflict)
            try sandbox.file("a.txt", "one\ntheirs, again and longer\n")

            #expect(await document.saveMerge("mine\ntheirs\n") == .conflict)

            #expect(try sandbox.contents("a.txt") == "one\ntheirs, again and longer\n")
            #expect(document.text == "mine\n")
            #expect(document.isDirty)
            #expect(document.diskState == .changed)
            #expect(document.theirsText == "one\ntheirs, again and longer\n")
            #expect(document.observedVersion == (try await access.stat(path)).version)
            #expect(document.baseText == "one\n")
            document.buffer.undoManager.undo()
            #expect(document.text == "one\n", "the merge left no undo step behind")
        }
    }

    /// The merge was made against an older agent's text than the conflict
    /// now shows (a check landed first): writing it would overwrite the
    /// newer change, so nothing is written and the conflict stands.
    @Test func saveMergeOfAnOlderAgentTextWritesNothing() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let document = try await open(try sandbox.file("a.txt", "one\n"), access)
            type("mine\n", into: document)
            try sandbox.file("a.txt", "one\ntheirs\n")
            #expect(await document.checkDisk() == .conflict)
            try sandbox.file("a.txt", "one\ntheirs, newer and longer\n")
            #expect(await document.checkDisk() == .conflict)

            #expect(await document.saveMerge("mine\ntheirs\n", mergedWith: "one\ntheirs\n") == .conflict)

            #expect(access.writes.isEmpty)
            #expect(try sandbox.contents("a.txt") == "one\ntheirs, newer and longer\n")
            #expect(document.text == "mine\n")
            #expect(document.diskState == .changed)
            #expect(document.theirsText == "one\ntheirs, newer and longer\n")
        }
    }

    /// Yours moved on since the merge was made (typing in another pane
    /// showing the file): nothing is written, and the buffer keeps the typing.
    @Test func saveMergeOfAnOlderMineWritesNothing() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let document = try await open(try sandbox.file("a.txt", "one\n"), access)
            type("mine\n", into: document)
            try sandbox.file("a.txt", "one\ntheirs\n")
            #expect(await document.checkDisk() == .conflict)
            type("mine\ntyped elsewhere\n", into: document)

            #expect(await document.saveMerge("mine\ntheirs\n", mergedWith: "one\ntheirs\n", mine: "mine\n") == .conflict)

            #expect(access.writes.isEmpty)
            #expect(try sandbox.contents("a.txt") == "one\ntheirs\n")
            #expect(document.text == "mine\ntyped elsewhere\n")
            #expect(document.diskState == .changed)
        }
    }

    /// Disconnected during the merge: the result is adopted as an unsaved
    /// edit based on the agent's version, pending; nothing is written until
    /// a save, which then expects the agent's version.
    @Test func saveMergeOfflineAdoptsResultAsPending() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let path = try sandbox.file("a.txt", "one\n")
            let document = try await open(path, access, host: Self.remote)
            type("mine\n", into: document)
            try sandbox.file("a.txt", "one\ntheirs\n")
            #expect(await document.checkDisk() == .conflict)
            let theirsVersion = document.observedVersion
            document.isHostConnected = { _ in false }
            access.isOffline = true

            #expect(await document.saveMerge("mine\ntheirs\n") == .pending)

            #expect(access.writes.isEmpty)
            #expect(try sandbox.contents("a.txt") == "one\ntheirs\n")
            #expect(document.text == "mine\ntheirs\n")
            #expect(document.isDirty)
            #expect(document.isPendingSave)
            #expect(document.diskState == .inSync)
            #expect(document.baseText == "one\ntheirs\n")
            #expect(document.baseVersion == theirsVersion)
            #expect(document.errorMessage == nil)

            access.isOffline = false
            #expect(await document.save() == .saved)
            #expect(try sandbox.contents("a.txt") == "mine\ntheirs\n")
            #expect(!document.isPendingSave)
        }
    }

    /// A connection error while the machine is connected fails with the
    /// real error: the conflict and the buffer stay as they were.
    @Test func saveMergeConnectionErrorWhileConnectedFails() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let document = try await open(try sandbox.file("a.txt", "one\n"), access, host: Self.remote)
            type("mine\n", into: document)
            try sandbox.file("a.txt", "one\ntheirs\n")
            #expect(await document.checkDisk() == .conflict)
            document.isHostConnected = { _ in true }
            access.isOffline = true

            let message = LeoFileAccessError.disconnected.localizedDescription
            #expect(await document.saveMerge("mine\ntheirs\n") == .failed(message))

            #expect(document.text == "mine\n")
            #expect(document.diskState == .changed)
            #expect(!document.isPendingSave)
            #expect(document.errorMessage == message)
        }
    }

    /// Save Merge resolves a text conflict only: without one it writes nothing.
    @Test func saveMergeWithoutAConflictWritesNothing() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoOfflineAccess(local)
            let document = try await open(try sandbox.file("a.txt", "one\n"), access)
            type("mine\n", into: document)

            #expect(await document.saveMerge("merged\n") == .unchanged)

            #expect(access.writes.isEmpty)
            #expect(document.text == "mine\n")
        }
    }
}
