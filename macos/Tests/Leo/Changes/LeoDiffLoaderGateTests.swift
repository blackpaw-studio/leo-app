import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Files the diff view shows a message for instead of two texts: a diff git
/// found isn't UTF-8, or the working file opened read-only because it isn't
/// UTF-8 or is too large to edit.
@MainActor
struct LeoDiffLoaderGateTests {
    @Test func aDiffThatIsNotUTF8GetsAMessage() {
        let valid = LeoDiffFixtures.file()
        let diff = valid.diff
        let invalid = LeoFileDiff(
            path: diff.path, oldPath: nil, status: .modified, similarity: nil, oldMode: nil, newMode: nil, isBinary: false,
            isSubmodule: false, hunks: diff.hunks, isValidUTF8: false, oldBlob: nil, newBlob: nil)
        #expect(LeoDiffLoader.message(for: valid) == nil)
        #expect(LeoDiffLoader.message(for: LeoChangedFile(diff: invalid, state: .loaded, additions: 1, deletions: 1)) == LeoDiffLoader.undecodable)
    }

    /// Loads the fixture's file from a working tree holding `bytes`, opened under `policy`.
    private func load(_ bytes: Data, policy: LeoEditorContentPolicy = .default) async throws -> (LeoDiffViewRig, LeoEditorDocumentStore, URL) {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("leo-diff-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("Sources"), withIntermediateDirectories: true)
        try bytes.write(to: directory.appendingPathComponent("Sources/Value.swift"))
        let file = LeoDiffFixtures.file()
        let source = LeoFakeChangesSource {
            $0.root = directory.path
            $0.lists[.allChanges] = LeoChangesFixtures.set([file])
            $0.loaded[file.path] = file
        }
        let store = LeoEditorDocumentStore()
        let rig = LeoDiffViewRig(source: source, documents: .store(store, makeAccess: { _ in LeoFileAccessor.local() }, policy: policy))
        await rig.changes.model.open()
        await rig.controller.load(path: file.path)
        return (rig, store, directory)
    }

    @Test func aWorkingFileThatIsNotUTF8GetsAMessage() async throws {
        var bytes = Data(LeoDiffFixtures.new.utf8)
        bytes.append(contentsOf: [0xC3, 0x28, 0x0A])  // an invalid sequence
        let (rig, store, directory) = try await load(bytes)
        defer { try? FileManager.default.removeItem(at: directory) }
        defer { Task { await rig.close() } }

        #expect(rig.controller.newSide == nil)
        #expect(rig.controller.messageText == LeoDiffLoader.undecodable)
        await leoWaitUntil { store.documents.count == 0 }
        #expect(store.documents.count == 0, "the document is let go")
    }

    @Test func aWorkingFileTooLargeToEditGetsAMessage() async throws {
        let policy = LeoEditorContentPolicy(editableLimit: 64, readLimit: 1_000_000)
        let (rig, store, directory) = try await load(Data(LeoDiffFixtures.new.utf8), policy: policy)
        defer { try? FileManager.default.removeItem(at: directory) }
        defer { Task { await rig.close() } }

        #expect(rig.controller.newSide == nil)
        #expect(rig.controller.messageText == LeoDiffLoader.tooLargeMessage)
        await leoWaitUntil { store.documents.count == 0 }
        #expect(store.documents.count == 0, "the document is let go")
    }
}
