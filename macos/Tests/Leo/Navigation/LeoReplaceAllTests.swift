import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Replace All, Replace in This File and Undo Replace All (spec 04, acceptance 4): real files in
/// a sandbox through local file access, and real buffers in a row's editor.
@MainActor
struct LeoReplaceAllTests {
    static let old = "OldName"
    static let new = "NewName"

    /// rg's report for `path`: each line with every `old` in it.
    static func reported(_ path: String, _ lines: [(Int, String)]) -> LeoRgFile {
        LeoRgFile(path: path, lines: lines.map { number, text in
            (number, text, text.ranges(of: old).map { range in
                let start = text.utf8.distance(from: text.startIndex, to: range.lowerBound)
                return start..<(start + old.utf8.count)
            })
        })
    }

    @MainActor struct Rig {
        let pane: LeoRowPane
        let model: LeoProjectSearchModel
        let replace: LeoReplaceAllCoordinator
        let root: String

        func document(_ path: String) async throws -> LeoEditorDocument {
            let fileID = LeoEditorFileID(host: .local, path: (root as NSString).appendingPathComponent(path))
            try await pane.tabs.open(fileID)
            return try #require(pane.tabs.tab(for: fileID)?.document)
        }
    }

    static func rig(
        root: String, reported: [LeoRgFile], replacement: String = new, policy: LeoEditorContentPolicy = .default,
        access: @escaping @MainActor () -> any LeoFileAccess = { LeoFileAccessor.local() }
    ) async -> Rig {
        let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
        let model = await LeoSearchTestSupport.searched(reported, pattern: old, replacement: replacement, root: root)
        let replace = LeoReplaceAllCoordinator(
            search: model, host: .local, root: root, store: { [weak pane] in pane?.tabs.store },
            makeAccess: { _ in access() }, policy: policy)
        return Rig(pane: pane, model: model, replace: replace, root: root)
    }

    /// Types `text` at the end of the document, as its own undo step.
    static func type(_ text: String, into document: LeoEditorDocument) {
        document.buffer.replaceUndoably(with: document.text + text, actionName: "Typing", isOwnGroup: true)
    }

    static func confirmation(_ start: LeoReplaceAllStart) throws -> LeoReplaceAllConfirmation {
        guard case .confirm(let confirmation) = start else {
            Issue.record("expected a confirmation, got \(start)")
            throw CancellationError()
        }
        return confirmation
    }

    static func report(_ outcome: LeoReplaceAllOutcome?) throws -> LeoReplaceAllReport {
        guard case .done(let report)? = outcome else {
            Issue.record("expected a report, got \(String(describing: outcome))")
            throw CancellationError()
        }
        return report
    }

    // MARK: Replace All

    @Test
    func changesExactlyPlannerCount() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            try sandbox.file("a.swift", "\(Self.old)\n\(Self.old) \(Self.old)\n")
            try sandbox.file("b.swift", "let x = \(Self.old)\n")
            try sandbox.file("d.swift", "nothing here now\n")
            // rg saw one match in a (the file grew since), and one in d (gone since).
            let rig = await Self.rig(root: sandbox.root, reported: [
                Self.reported("a.swift", [(1, Self.old)]),
                Self.reported("b.swift", [(1, "let x = \(Self.old)")]),
                Self.reported("d.swift", [(1, Self.old)]),
            ])
            #expect(rig.model.replaceLabel == "Replace All · 3 in 3 Files")

            let confirmation = try Self.confirmation(await rig.replace.replaceAll())
            #expect(confirmation.replacements == 4)
            #expect(confirmation.files == 2)
            #expect(confirmation.title == "Replace 4 occurrences in 2 files?")
            #expect(rig.replace.confirmation == confirmation)

            let report = try Self.report(await rig.replace.confirm())
            #expect(report.replacements == 4)
            #expect(report.files == 2)
            #expect(report.skipped.isEmpty)
            #expect(report.message == "Replaced 4 occurrences in 2 files.")
            #expect(rig.replace.confirmation == nil)
            #expect(try sandbox.contents("a.swift") == "\(Self.new)\n\(Self.new) \(Self.new)\n")
            #expect(try sandbox.contents("b.swift") == "let x = \(Self.new)\n")
            #expect(try sandbox.contents("d.swift") == "nothing here now\n")
            await rig.pane.release()
        }
    }

    @Test
    func openDirtyBufferEditedUndoablyNotSaved() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let onDisk = "let a = \(Self.old)\n"
            try sandbox.file("a.swift", onDisk)
            let rig = await Self.rig(root: sandbox.root, reported: [Self.reported("a.swift", [(1, "let a = \(Self.old)")])])
            let document = try await rig.document("a.swift")
            Self.type("// typed\n", into: document)
            #expect(document.isDirty)

            _ = try Self.confirmation(await rig.replace.replaceAll())
            let report = try Self.report(await rig.replace.confirm())

            #expect(report.replacements == 1)
            #expect(document.text == "let a = \(Self.new)\n// typed\n")
            #expect(document.isDirty)
            #expect(try sandbox.contents("a.swift") == onDisk)
            // One undo takes back the replacement alone; the next, the typing.
            document.buffer.undoManager.undo()
            #expect(document.text == "let a = \(Self.old)\n// typed\n")
            document.buffer.undoManager.undo()
            #expect(document.text == onDisk)
            await rig.pane.release()
        }
    }

    @Test
    func fileChangedBetweenPlanAndWriteSkippedAndListed() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            for name in ["a.swift", "b.swift", "c.swift"] { try sandbox.file(name, "\(Self.old)\n") }
            let rig = await Self.rig(root: sandbox.root, reported: ["a.swift", "b.swift", "c.swift"].map {
                Self.reported($0, [(1, Self.old)])
            })
            let open = try await rig.document("c.swift")

            _ = try Self.confirmation(await rig.replace.replaceAll())
            // Between planning and writing: an agent rewrites b, the user types into c.
            try sandbox.file("b.swift", "\(Self.old) changed by an agent\n")
            Self.type("// typed\n", into: open)
            let report = try Self.report(await rig.replace.confirm())

            #expect(try sandbox.contents("a.swift") == "\(Self.new)\n")
            #expect(try sandbox.contents("b.swift") == "\(Self.old) changed by an agent\n")
            #expect(open.text == "\(Self.old)\n// typed\n")
            #expect(report.replacements == 1)
            #expect(report.files == 1)
            #expect(report.skipped == [
                LeoReplaceSkip(path: "b.swift", reason: .changed), LeoReplaceSkip(path: "c.swift", reason: .changed),
            ])
            #expect(report.skippedLines == ["2 files changed since the search and were not modified: b.swift, c.swift"])
            await rig.pane.release()
        }
    }

    @Test
    func over5MBAndReadOnlySkipped() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let policy = LeoEditorContentPolicy(editableLimit: 64, readLimit: 64)
            try sandbox.file("big.swift", Self.old + String(repeating: "x", count: 100) + "\n")
            try sandbox.file("bin.swift", "\(Self.old)\u{0}\n")
            try sandbox.file("ro.swift", "\(Self.old)\u{0}\n")
            try sandbox.file("ok.swift", "\(Self.old)\n")
            let rig = await Self.rig(
                root: sandbox.root, reported: ["big.swift", "bin.swift", "ok.swift", "ro.swift"].map { Self.reported($0, [(1, Self.old)]) },
                policy: policy)
            let readOnly = try await rig.document("ro.swift")
            #expect(readOnly.isReadOnly)

            _ = try Self.confirmation(await rig.replace.replaceAll())
            let report = try Self.report(await rig.replace.confirm())

            #expect(try sandbox.contents("ok.swift") == "\(Self.new)\n")
            #expect(try sandbox.contents("big.swift").hasPrefix(Self.old))
            #expect(try sandbox.contents("bin.swift") == "\(Self.old)\u{0}\n")
            #expect(try sandbox.contents("ro.swift") == "\(Self.old)\u{0}\n")
            #expect(report.skipped == [
                LeoReplaceSkip(path: "big.swift", reason: .tooLarge), LeoReplaceSkip(path: "bin.swift", reason: .notText),
                LeoReplaceSkip(path: "ro.swift", reason: .readOnly),
            ])
            #expect(report.skippedLines.contains("1 file open read-only was not modified: ro.swift"))
            await rig.pane.release()
        }
    }

    @Test
    func lossyAndDeletedPathsSkippedAndListed() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            try sandbox.file("ok.swift", "\(Self.old)\n")
            var lossy = Self.reported("bad", [(1, Self.old)])
            lossy.pathBytes = [0x62, 0xFF, 0x2E, 0x73]
            let rig = await Self.rig(root: sandbox.root, reported: [
                lossy, Self.reported("gone.swift", [(1, Self.old)]), Self.reported("struck.swift", [(1, Self.old)]),
                Self.reported("ok.swift", [(1, Self.old)]),
            ])
            rig.model.markDeleted("struck.swift")

            let confirmation = try Self.confirmation(await rig.replace.replaceAll())
            #expect(confirmation.files == 1)
            let report = try Self.report(await rig.replace.confirm())

            #expect(try sandbox.contents("ok.swift") == "\(Self.new)\n")
            #expect(Set(report.skipped.map(\.reason)) == [.lossyPath, .deleted])
            #expect(report.skipped.filter { $0.reason == .deleted }.map(\.path) == ["gone.swift", "struck.swift"])
            await rig.pane.release()
        }
    }

    @Test
    func refusesPathsOutsideTheWorkspace() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let root = try sandbox.directory("ws")
            try sandbox.directory("outside")
            try sandbox.file("outside/secret.swift", "\(Self.old)\n")
            try sandbox.file("ws/ok.swift", "\(Self.old)\n")
            try sandbox.symlink("ws/link", to: sandbox.path("outside"))
            try sandbox.symlink("ws/filelink.swift", to: sandbox.path("outside/secret.swift"))
            let escapes = ["../outside/secret.swift", sandbox.path("outside/secret.swift"), "link/secret.swift", "filelink.swift"]
            let rig = await Self.rig(root: root, reported: (escapes + ["ok.swift"]).map { Self.reported($0, [(1, Self.old)]) })

            _ = try Self.confirmation(await rig.replace.replaceAll())
            let report = try Self.report(await rig.replace.confirm())

            #expect(try sandbox.contents("outside/secret.swift") == "\(Self.old)\n")
            #expect(try sandbox.contents("ws/ok.swift") == "\(Self.new)\n")
            #expect(Set(report.skipped) == Set(escapes.map { LeoReplaceSkip(path: $0, reason: .outsideWorkspace) }))
            await rig.pane.release()
        }
    }

    // MARK: Undo Replace All

    @Test
    func undoRestoresOnlyFilesStillAtWrittenVersion() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            for name in ["a.swift", "b.swift"] { try sandbox.file(name, "\(Self.old)\n") }
            let rig = await Self.rig(root: sandbox.root, reported: ["a.swift", "b.swift"].map { Self.reported($0, [(1, Self.old)]) })
            _ = try Self.confirmation(await rig.replace.replaceAll())
            let report = try Self.report(await rig.replace.confirm())
            #expect(report.canUndo)
            #expect(rig.replace.notice?.canUndo == true)
            try sandbox.file("b.swift", "an agent's \(Self.new) edit\n")

            let undo = try #require(await rig.replace.undoReplaceAll())

            #expect(try sandbox.contents("a.swift") == "\(Self.old)\n")
            #expect(try sandbox.contents("b.swift") == "an agent's \(Self.new) edit\n")
            #expect(undo.restored == 1)
            #expect(undo.notRestored == [LeoReplaceSkip(path: "b.swift", reason: .changed)])
            #expect(undo.lines == ["Restored 1 file.", "1 file changed since Replace All and was not restored: b.swift"])
            #expect(rig.replace.notice?.canUndo == false)
            #expect(await rig.replace.undoReplaceAll() == nil)
            await rig.pane.release()
        }
    }

    @Test
    func undoBufferOnlyIfTopOfStack() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            for name in ["x.swift", "y.swift"] { try sandbox.file(name, "\(Self.old)\n") }
            let rig = await Self.rig(root: sandbox.root, reported: ["x.swift", "y.swift"].map { Self.reported($0, [(1, Self.old)]) })
            let x = try await rig.document("x.swift")
            let y = try await rig.document("y.swift")
            _ = try Self.confirmation(await rig.replace.replaceAll())
            _ = try Self.report(await rig.replace.confirm())
            #expect(x.text == "\(Self.new)\n")
            Self.type("// typed\n", into: y)

            let undo = try #require(await rig.replace.undoReplaceAll())

            #expect(x.text == "\(Self.old)\n")
            #expect(!x.isDirty)
            #expect(y.text == "\(Self.new)\n// typed\n")
            #expect(undo.restored == 1)
            #expect(undo.notRestored == [LeoReplaceSkip(path: "y.swift", reason: .changed)])
            await rig.pane.release()
        }
    }

    // MARK: Gating

    @Test
    func offlineDisabled() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            try sandbox.file("a.swift", "\(Self.old)\n")
            let rig = await Self.rig(root: sandbox.root, reported: [Self.reported("a.swift", [(1, Self.old)])])
            let document = try await rig.document("a.swift")
            let tab = try #require(rig.pane.tabs.tab(for: document.fileID))

            rig.model.offlineReason = "Dionysus is offline"
            #expect(await rig.replace.replaceAll() == .refused("Dionysus is offline"))
            #expect(rig.replace.confirmation == nil)
            #expect(await rig.replace.replaceInFile(tab) == .refused("Dionysus is offline"))
            #expect(document.text == "\(Self.old)\n")

            // Offline between the confirmation and the write: nothing is written.
            rig.model.offlineReason = nil
            await rig.model.settled()
            _ = try Self.confirmation(await rig.replace.replaceAll())
            rig.model.offlineReason = "Dionysus is offline"
            #expect(await rig.replace.confirm() == .refused("Dionysus is offline"))
            #expect(rig.replace.confirmation == nil)
            #expect(document.text == "\(Self.old)\n")
            #expect(try sandbox.contents("a.swift") == "\(Self.old)\n")
            await rig.pane.release()
        }
    }

    @Test
    func undoWhileOfflineKeepsTheUndo() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            try sandbox.file("a.swift", "\(Self.old)\n")
            let rig = await Self.rig(root: sandbox.root, reported: [Self.reported("a.swift", [(1, Self.old)])])
            _ = try Self.confirmation(await rig.replace.replaceAll())
            _ = try Self.report(await rig.replace.confirm())

            rig.model.offlineReason = "Dionysus is offline"
            #expect(await rig.replace.undoReplaceAll() == nil)
            #expect(rig.replace.notice == LeoReplaceNotice(lines: ["Dionysus is offline"], canUndo: true))
            #expect(try sandbox.contents("a.swift") == "\(Self.new)\n")

            rig.model.offlineReason = nil
            await rig.model.settled()
            #expect(await rig.replace.undoReplaceAll()?.restored == 1)
            #expect(try sandbox.contents("a.swift") == "\(Self.old)\n")
            await rig.pane.release()
        }
    }

    // MARK: Replace in This File

    @Test
    func replaceInFileEditsOnlyThatBuffer() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            try sandbox.file("a.swift", "\(Self.old) \(Self.old)\n")
            try sandbox.file("b.swift", "\(Self.old)\n")
            let rig = await Self.rig(root: sandbox.root, reported: ["a.swift", "b.swift"].map { Self.reported($0, [(1, Self.old)]) })
            let document = try await rig.document("a.swift")
            let tab = try #require(rig.pane.tabs.tab(for: document.fileID))

            let outcome = await rig.replace.replaceInFile(tab)

            #expect(try Self.report(outcome).replacements == 2)
            #expect(document.text == "\(Self.new) \(Self.new)\n")
            #expect(document.isDirty)
            #expect(try sandbox.contents("a.swift") == "\(Self.old) \(Self.old)\n")
            #expect(try sandbox.contents("b.swift") == "\(Self.old)\n")
            document.buffer.undoManager.undo()
            #expect(document.text == "\(Self.old) \(Self.old)\n")
            await rig.pane.release()
        }
    }
}
