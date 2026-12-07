import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// An agent edits an open file (agent-edit spec): a clean buffer follows it
/// as one undoable reload with a report; a dirty one is never changed, keeps
/// the agent's text beside it, and never saves until Keep Mine, Take
/// Agent's or a merge. Every external change alters the file's size, since
/// SFTP v3 mtimes are whole seconds.
@MainActor
@Suite(.hostOnly, LeoSSHEndToEnd.trait)
struct LeoEditorDocumentAgentEditTests {
    private func open(
        _ path: String,
        _ access: any LeoFileAccess,
        policy: LeoEditorContentPolicy = .default
    ) async throws -> LeoEditorDocument {
        try await LeoEditorDocument.open(LeoEditorFileID(host: .local, path: path), access: access, policy: policy)
    }

    /// A keystroke: one undoable edit, as typing makes.
    private func type(_ text: String, into document: LeoEditorDocument) {
        document.buffer.replaceUndoably(with: text, actionName: "Typing")
    }

    // MARK: Clean reload

    @Test(arguments: LeoFileBackendKind.allCases)
    func cleanReloadReturnsReportWithDiff(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let path = try sandbox.file("a.txt", "one\ntwo\n")
            let document = try await open(path, access)
            try sandbox.file("a.txt", "one\n2\nthree\n")

            let report = try #require(await document.checkDisk().report)

            #expect(report.oldText == "one\ntwo\n")
            #expect(report.newText == "one\n2\nthree\n")
            #expect(report.lineDiff == .changes([.modified(lines: 1..<2), .added(lines: 2..<3)]))
            #expect(report.changedLineCount == 2)
            #expect(report.burstStartText == "one\ntwo\n")
            #expect(!report.isHuge)
            #expect(report.isUndoable)
            #expect(document.text == "one\n2\nthree\n")
            #expect(!document.isDirty)
            #expect(document.diskState == .inSync)
            #expect(document.baseText == "one\n2\nthree\n")
            #expect(document.baseVersion == (try await access.stat(path)).version)
        }
    }

    /// Acceptance 1: Undo (Undo Reload) puts the old text back as an unsaved
    /// edit based on the agent's version; saving it is an explicit overwrite.
    @Test(arguments: LeoFileBackendKind.allCases)
    func reloadIsOneUndoGroupRestoringOldTextAsUnsaved(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let path = try sandbox.file("a.txt", "one\n")
            let document = try await open(path, access)
            try sandbox.file("a.txt", "the agent's text\n")
            #expect(await document.checkDisk().isReloaded)
            let agentVersion = try await access.stat(path).version

            document.buffer.undoManager.undo()

            #expect(document.text == "one\n")
            #expect(document.isDirty)
            #expect(document.diskState == .inSync)
            #expect(document.baseVersion == agentVersion)
            #expect(document.baseText == "the agent's text\n")
            #expect(await document.save() == .saved)
            #expect(try sandbox.contents("a.txt") == "one\n")
        }
    }

    /// Reloads that land while the notice is up, with no edit between,
    /// undo as one: back to the text before the first. The user's own undo
    /// history before the burst survives it.
    @Test func burstUndoRestoresPreBurstText() async throws {
        try await withLeoFileSandbox(.local) { sandbox, access in
            let document = try await open(try sandbox.file("a.txt", "a\n"), access)
            type("a\nmine\n", into: document)
            #expect(await document.save() == .saved)

            try sandbox.file("a.txt", "a\nmine\nB\n")
            #expect(await document.checkDisk().report?.burstStartText == "a\nmine\n")
            try sandbox.file("a.txt", "a\nmine\nB\nCC\n")
            let second = try #require(await document.checkDisk().report)

            #expect(second.oldText == "a\nmine\nB\n")
            #expect(second.burstStartText == "a\nmine\n")
            document.buffer.undoManager.undo()
            #expect(document.text == "a\nmine\n")
            #expect(document.isDirty)
            document.buffer.undoManager.undo()
            #expect(document.text == "a\n", "the user's own edit is still undoable")
        }
    }

    /// A burst ends when the notice goes (or on an edit): the next reload
    /// starts a new one, and the earlier reload stays undoable on its own.
    @Test func endedBurstKeepsTheEarlierReloadsUndo() async throws {
        try await withLeoFileSandbox(.local) { sandbox, access in
            let document = try await open(try sandbox.file("a.txt", "A\n"), access)
            try sandbox.file("a.txt", "A\nB\n")
            #expect(await document.checkDisk().isReloaded)
            document.endReloadBurst()
            try sandbox.file("a.txt", "A\nB\nCC\n")

            #expect(await document.checkDisk().report?.burstStartText == "A\nB\n")

            document.buffer.undoManager.undo()
            #expect(document.text == "A\nB\n")
            document.buffer.undoManager.undo()
            #expect(document.text == "A\n")
        }
    }

    // MARK: Apply-time clean check

    /// Typing while the reload reads the file: the reload never lands; the
    /// change is a conflict with the agent's text kept beside the buffer.
    @Test(.timeLimit(.minutes(1)))
    func keystrokeDuringReadTurnsReloadIntoConflict() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoGatedReadAccess(local)
            let path = try sandbox.file("a.txt", "one")
            let document = try await open(path, access)
            try sandbox.file("a.txt", "one, then two")
            access.gatesReads = true
            let check = Task { await document.checkDisk() }
            await access.waitUntilReading()

            type("one!", into: document)
            access.release()

            #expect(await check.value == .conflict)
            #expect(document.text == "one!")
            #expect(document.isDirty)
            #expect(document.diskState == .changed)
            #expect(document.theirsText == "one, then two")
            #expect(document.observedVersion == (try await local.stat(path)).version)
        }
    }

    /// Marked text (an input method composing) counts as dirty at apply time.
    @Test(.timeLimit(.minutes(1)))
    func markedTextDuringReadTurnsReloadIntoConflict() async throws {
        try await withLeoFileSandbox(.local) { sandbox, local in
            let access = LeoGatedReadAccess(local)
            let document = try await open(try sandbox.file("a.txt", "one"), access)
            let view = LeoHostedEditorView(document.buffer)
            defer { view.close() }
            try sandbox.file("a.txt", "one, then two")
            access.gatesReads = true
            let check = Task { await document.checkDisk() }
            await access.waitUntilReading()

            view.compose("\u{3042}")
            access.release()

            #expect(await check.value == .conflict)
            #expect(document.buffer.text == "one\u{3042}")
            #expect(document.diskState == .changed)
            #expect(document.theirsText == "one, then two")
            view.textView.unmarkText()
            #expect(document.buffer.text == "one\u{3042}", "nothing waited to land after the composition")
        }
    }

    // MARK: Dirty buffer

    /// Acceptance 2: an agent write never changes a dirty buffer.
    @Test(arguments: LeoFileBackendKind.allCases)
    func dirtyChangeKeepsBufferAndTheirsText(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let path = try sandbox.file("a.txt", "one")
            let document = try await open(path, access)
            let openedVersion = document.baseVersion
            document.edit("mine")
            try sandbox.file("a.txt", "theirs, longer")

            #expect(await document.checkDisk() == .conflict)

            #expect(document.text == "mine")
            #expect(document.isDirty)
            #expect(document.diskState == .changed)
            #expect(document.theirsText == "theirs, longer")
            #expect(document.observedVersion == (try await access.stat(path)).version)
            #expect(document.baseText == "one")
            #expect(document.baseVersion == openedVersion)
        }
    }

    /// Acceptance 2: ⌘S never writes while conflicted, however often the
    /// agent writes again.
    @Test(arguments: LeoFileBackendKind.allCases)
    func saveWhileConflictedNeverWrites(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let path = try sandbox.file("a.txt", "one")
            let document = try await open(path, access)
            document.edit("mine")
            try sandbox.file("a.txt", "theirs, longer")
            #expect(await document.checkDisk() == .conflict)

            #expect(await document.save() == .needsResolution)
            #expect(try sandbox.contents("a.txt") == "theirs, longer")

            try sandbox.file("a.txt", "theirs again, even longer")
            #expect(await document.checkDisk() == .conflict)
            #expect(document.theirsText == "theirs again, even longer")
            #expect(await document.save() == .needsResolution)
            #expect(try sandbox.contents("a.txt") == "theirs again, even longer")
            #expect(document.text == "mine")
        }
    }

    @Test(arguments: LeoFileBackendKind.allCases)
    func takeTheirsIsUndoableBackToMineUnsaved(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let path = try sandbox.file("a.txt", "one\n")
            let document = try await open(path, access)
            type("mine\n", into: document)
            try sandbox.file("a.txt", "theirs, longer\n")
            #expect(await document.checkDisk() == .conflict)
            let observed = document.observedVersion

            await document.takeTheirs()

            #expect(document.text == "theirs, longer\n")
            #expect(!document.isDirty)
            #expect(document.diskState == .inSync)
            #expect(document.baseVersion == observed)
            document.buffer.undoManager.undo()
            #expect(document.text == "mine\n")
            #expect(document.isDirty)
            #expect(document.diskState == .inSync)
            #expect(await document.save() == .saved)
            #expect(try sandbox.contents("a.txt") == "mine\n")
        }
    }

    /// The agent's version isn't editable text (past the editable limit):
    /// Take Agent's can't make it one undoable edit, so it refuses, leaving
    /// the buffer, its undo and the conflict as they were (Reload, which
    /// forgets undo, is the explicit way to take it).
    @Test func takeTheirsRefusesANonTextVersionKeepingBufferAndUndo() async throws {
        try await withLeoFileSandbox(.local) { sandbox, access in
            let policy = LeoEditorContentPolicy(editableLimit: 20, readLimit: 1000)
            let document = try await open(try sandbox.file("a.txt", "one\n"), access, policy: policy)
            type("mine\n", into: document)
            try sandbox.file("a.txt", String(repeating: "theirs, past the limit\n", count: 3))
            #expect(await document.checkDisk() == .conflict)

            #expect(await document.takeTheirs() == false)

            #expect(document.text == "mine\n")
            #expect(document.isDirty)
            #expect(document.diskState == .changed)
            #expect(document.errorMessage != nil, "the refusal says why")
            document.buffer.undoManager.undo()
            #expect(document.text == "one\n", "undo is intact")
        }
    }

    /// Acceptance 4: Keep Mine writes yours over the version it saw, and the
    /// agent's text stays in memory.
    @Test(arguments: LeoFileBackendKind.allCases)
    func keepMineWritesExpectingObservedAndKeepsTheirs(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let path = try sandbox.file("a.txt", "one")
            let document = try await open(path, access)
            document.edit("mine")
            try sandbox.file("a.txt", "theirs, longer")
            #expect(await document.checkDisk() == .conflict)

            #expect(await document.keepMine() == .saved)

            #expect(try sandbox.contents("a.txt") == "mine")
            #expect(!document.isDirty)
            #expect(document.diskState == .inSync)
            #expect(document.theirsText == "theirs, longer")
            #expect(document.baseVersion == (try await access.stat(path)).version)
        }
    }

    /// Keep Mine expects exactly the version the banner showed: a newer
    /// agent write is never overwritten.
    @Test(arguments: LeoFileBackendKind.allCases)
    func keepMineOverANewerAgentWriteConflicts(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let document = try await open(try sandbox.file("a.txt", "one"), access)
            document.edit("mine")
            try sandbox.file("a.txt", "theirs, longer")
            #expect(await document.checkDisk() == .conflict)
            try sandbox.file("a.txt", "theirs again, even longer")

            #expect(await document.keepMine() == .conflict)

            #expect(try sandbox.contents("a.txt") == "theirs again, even longer")
            #expect(document.diskState == .changed)
            #expect(document.theirsText == "theirs again, even longer")
            #expect(document.text == "mine")
        }
    }

    /// The spec's "identical" row: no conflict; clean against the new base.
    @Test(arguments: LeoFileBackendKind.allCases)
    func identicalToYoursBecomesClean(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let path = try sandbox.file("a.txt", "one")
            let document = try await open(path, access)
            document.edit("the same, longer")
            try sandbox.file("a.txt", "the same, longer")

            #expect(await document.checkDisk() == .unchanged)

            #expect(!document.isDirty)
            #expect(document.diskState == .inSync)
            #expect(document.baseVersion == (try await access.stat(path)).version)
            #expect(document.text == "the same, longer")
            #expect(await document.save() == .unchanged)
        }
    }

    // MARK: Deleted

    @Test(arguments: LeoFileBackendKind.allCases)
    func deletedCleanRestoresWithExclusiveCreate(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let path = try sandbox.file("a.txt", "one")
            let document = try await open(path, access)
            try FileManager.default.removeItem(atPath: path)
            #expect(await document.checkDisk() == .deleted)

            #expect(await document.restore() == .saved)

            #expect(try sandbox.contents("a.txt") == "one")
            #expect(document.diskState == .inSync)
            #expect(!document.isDirty)
            #expect(document.baseVersion == (try await access.stat(path)).version)
        }
    }

    /// Restore never replaces a file someone created since the check.
    @Test(arguments: LeoFileBackendKind.allCases)
    func restoreOverARecreatedFileConflicts(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let path = try sandbox.file("a.txt", "one")
            let document = try await open(path, access)
            try FileManager.default.removeItem(atPath: path)
            #expect(await document.checkDisk() == .deleted)
            try sandbox.file("a.txt", "recreated, longer")

            #expect(await document.restore() == .conflict)

            #expect(try sandbox.contents("a.txt") == "recreated, longer")
            #expect(document.diskState == .changed)
            #expect(document.theirsText == "recreated, longer")
        }
    }

    @Test(arguments: LeoFileBackendKind.allCases)
    func deletedDirtySaveRecreates(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let path = try sandbox.file("a.txt", "one")
            let document = try await open(path, access)
            document.edit("mine")
            try FileManager.default.removeItem(atPath: path)
            #expect(await document.checkDisk() == .deleted)
            #expect(await document.save() == .needsResolution)
            #expect(!FileManager.default.fileExists(atPath: path))

            #expect(await document.restore() == .saved)

            #expect(try sandbox.contents("a.txt") == "mine")
            #expect(!document.isDirty)
            #expect(document.diskState == .inSync)
        }
    }

    @Test(arguments: LeoFileBackendKind.allCases)
    func replacedByDirectoryTreatedAsDeletedRestoreRefused(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let path = try sandbox.file("a.txt", "one")
            let document = try await open(path, access)
            try FileManager.default.removeItem(atPath: path)
            try sandbox.directory("a.txt")

            #expect(await document.checkDisk() == .deleted)
            #expect(document.diskState == .deleted)

            let message = LeoFileAccessError.isADirectory(path: path).localizedDescription
            #expect(await document.restore() == .failed(message))
            #expect(document.errorMessage == message)
            var isDirectory: ObjCBool = false
            #expect(FileManager.default.fileExists(atPath: path, isDirectory: &isDirectory) && isDirectory.boolValue)
            #expect(document.text == "one")
        }
    }

    /// A FIFO is never read (that would block): it counts as deleted.
    @Test func replacedByFIFOTreatedAsDeleted() async throws {
        try await withLeoFileSandbox(.local) { sandbox, access in
            let path = try sandbox.file("a.txt", "one")
            let document = try await open(path, access)
            try FileManager.default.removeItem(atPath: path)
            #expect(mkfifo(path, 0o644) == 0)

            #expect(await document.checkDisk() == .deleted)
            #expect(document.diskState == .deleted)
        }
    }

    // MARK: Huge files and line endings

    @Test func hugeFileReloadsWithoutHighlightData() async throws {
        try await withLeoFileSandbox(.local) { sandbox, access in
            let policy = LeoEditorContentPolicy(editableLimit: 10, readLimit: 100)
            let document = try await open(try sandbox.file("big.txt", "0123456789ab"), access, policy: policy)
            try sandbox.file("big.txt", "0123456789abcdef")

            let report = try #require(await document.checkDisk().report)

            #expect(report.isHuge)
            #expect(report.lineDiff == nil)
            #expect(report.changedLineCount == nil)
            #expect(!report.isUndoable)
            #expect(document.text == "0123456789abcdef")
            #expect(document.isTooLarge)
        }
    }

    /// The spec's line-ending row: CRLF ← LF is a whole-file change.
    @Test func crlfChangeIsWholeFileReload() async throws {
        try await withLeoFileSandbox(.local) { sandbox, access in
            let document = try await open(try sandbox.file("a.txt", "a\nb\nc\n"), access)
            try sandbox.file("a.txt", "a\r\nb\r\nc\r\n")

            let report = try #require(await document.checkDisk().report)

            #expect(report.lineDiff == .changes([.modified(lines: 0..<3)]))
            #expect(report.changedLineCount == 3)
            #expect(document.text == "a\r\nb\r\nc\r\n")
        }
    }
}

/// The buffer's reload undo, below the document.
@MainActor
@Suite(.hostOnly)
struct LeoEditorBufferReloadTests {
    /// A reload applied in the same run-loop pass as a typed edit is its
    /// own undo group: undoing it never takes the edit with it.
    @Test func reloadUndoNeverTakesAnEditFromTheSamePass() {
        let buffer = LeoEditorBuffer(text: "a\n")
        buffer.replaceUndoably(with: "a\nmine\n", actionName: "Typing")
        buffer.markSaved("a\nmine\n")

        buffer.reloadUndoably(to: "a\nmine\nagent\n")
        RunLoop.main.run(mode: .default, before: Date())

        buffer.undoManager.undo()
        #expect(buffer.text == "a\nmine\n")
        buffer.undoManager.undo()
        #expect(buffer.text == "a\n")
    }

    /// Redo after Undo Reload takes the agent's text back, clean.
    @Test func redoReappliesTheReloadClean() {
        let buffer = LeoEditorBuffer(text: "a\n")
        buffer.reloadUndoably(to: "a\nagent\n")
        buffer.markSaved("a\nagent\n")

        buffer.undoManager.undo()
        #expect(buffer.isDirty)
        buffer.undoManager.redo()

        #expect(buffer.text == "a\nagent\n")
        #expect(!buffer.isDirty)
    }
}

/// A view of `buffer` in a window of its own, for marked text.
@MainActor
final class LeoHostedEditorView {
    let window: NSWindow
    let textView: LeoEditorTextView

    init(_ buffer: LeoEditorBuffer) {
        let (scrollView, textView) = buffer.makeViewStack()
        self.textView = textView
        let frame = NSRect(x: 0, y: 0, width: 600, height: 400)
        window = NSWindow(contentRect: frame, styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = scrollView
        scrollView.frame = frame
        scrollView.layoutSubtreeIfNeeded()
    }

    /// Starts an input-method composition of `text` at the end.
    func compose(_ text: String) {
        textView.setSelectedRange(NSRange(location: textView.textLength, length: 0))
        textView.setMarkedText(text, selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    func close() {
        window.contentView = nil
        window.close()
    }
}
