import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A diff view whose new side is a real file's document (on a local temp
/// file), as the row's store opens it: what editing and Revert act on.
@MainActor
final class LeoDiffDocumentRig {
    let directory: URL
    let url: URL
    let store = LeoEditorDocumentStore()
    let fileID: LeoEditorFileID
    let sleeper = LeoDebounceSleeper()
    let rig: LeoDiffViewRig
    let old: String
    let new: String
    private(set) var opened: [String?] = []
    /// Every pause the diff asked to sleep, in order.
    private(set) var pauses: [Duration] = []
    var controller: LeoDiffViewController { rig.controller }

    private let access: @Sendable () -> any LeoFileAccess

    /// The file holds `new`; the index holds `old` (nothing staged). `access` reads and writes the file.
    init(
        old: String = LeoDiffFixtures.old, new: String = LeoDiffFixtures.new,
        source: LeoFakeChangesSource = LeoFakeChangesSource(),
        access: @escaping @Sendable () -> any LeoFileAccess = { LeoFileAccessor.local() }
    ) throws {
        self.old = old
        self.new = new
        self.access = access
        directory = FileManager.default.temporaryDirectory.appendingPathComponent("leo-diff-edit-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        url = directory.appendingPathComponent("Value.swift")
        try new.write(to: url, atomically: true, encoding: .utf8)
        fileID = LeoEditorFileID(host: .local, path: url.path)
        let sleeper = sleeper
        var opens: (String, Int?) -> Void = { _, _ in }
        var paused: (Duration) -> Void = { _ in }
        rig = LeoDiffViewRig(
            texts: LeoFakeDiffTextSource(old: old, head: new, index: old), source: source,
            documents: .store(store, makeAccess: { _ in access() })
        ) {
            $0.sleep = { duration in
                paused(duration)
                try await sleeper.sleep(duration)
            }
            $0.openInEditor = { path, line in opens(path, line) }
        }
        opens = { [weak self] path, line in self?.opened.append("\(path):\(line.map(String.init) ?? "-")") }
        paused = { [weak self] duration in self?.pauses.append(duration) }
    }

    /// The file's document, one more hold on it (an editor tab's, or the diff's).
    func document() async throws -> LeoEditorDocument {
        let fileID = fileID
        let access = access
        return try await store.acquire(fileID) { try await LeoEditorDocument.open(fileID, access: access(), policy: .default) }
    }

    /// Shows the file in `scope` with its document as the new side (the diff takes the hold).
    /// The index defaults to `old` (nothing staged); `.some(nil)` is an index that couldn't be read.
    @discardableResult
    func show(
        path: String = "Sources/Value.swift", scope: LeoDiffScope = .allChanges, headText: String? = nil, indexText: String?? = nil
    ) async throws -> LeoEditorDocument {
        let document = try await document()
        let file = LeoDiffFixtures.file(path, old: old, new: new)
        let index = indexText ?? old
        rig.texts.setIndex(index)
        controller.show(LeoDiffContent(
            file: file, scope: scope, oldText: old, newSide: .document(document), headText: headText, indexText: index))
        rig.layOut()
        // Revert is offered once the visible headers' chips are known, as for a user who can click it.
        await controller.settle()
        return document
    }

    var disk: String { (try? String(contentsOf: url, encoding: .utf8)) ?? "<unreadable>" }
    var diskBytes: Data { (try? Data(contentsOf: url)) ?? Data() }

    /// Someone else (the agent) writes the file.
    func writeOnDisk(_ text: String) throws {
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    func close() async {
        await rig.close()
        try? FileManager.default.removeItem(at: directory)
    }
}

extension LeoDiffFixtures {
    /// `new` with its first hunk (line 10 became three lines) reverted.
    static let newWithFirstHunkReverted: String = {
        var lines = newLines
        lines.replaceSubrange(9...11, with: [oldLines[9]])
        return text(lines)
    }()
}

extension LeoDiffSide {
    /// Types `text` at `location` as one keystroke event: its own closed undo
    /// group, as the run loop leaves it before the next event (a click on Revert).
    func typeAsOneEvent(_ text: String, at location: Int = 0) {
        let undo = buffer.undoManager
        undo.groupsByEvent = false
        undo.beginUndoGrouping()
        textView.setSelectedRange(NSRange(location: location, length: 0))
        textView.insertText(text, replacementRange: NSRange(location: location, length: 0))
        undo.endUndoGrouping()
        undo.groupsByEvent = true
        textView.breakUndoCoalescing()
    }
}
