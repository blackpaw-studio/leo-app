import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// Replace All and Replace in This File write only what is on screen, only to the search's
/// results, and only within a memory budget.
@MainActor
struct LeoReplaceAllGuardTests {
    private typealias Support = LeoReplaceAllTests
    private static let original = "\(Support.old)\n"

    /// A rig whose reads wait for `reads`, over `a.swift` holding one match.
    private static func heldRig(_ sandbox: LeoFileSandbox, reads: LeoReplaceReadGate) async throws -> Support.Rig {
        try sandbox.file("a.swift", original)
        return await Support.rig(root: sandbox.root, reported: [Support.reported("a.swift", [(1, Support.old)])], access: {
            LeoReplaceHeldAccess(base: LeoFileAccessor.local(), reads: reads)
        })
    }

    // MARK: The search changed

    @Test
    func aReplacementChangedMidPlanWritesNothing() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let reads = LeoReplaceReadGate()
            let rig = try await Self.heldRig(sandbox, reads: reads)

            let start = Task { await rig.replace.replaceAll() }
            await reads.arrivals(1)
            rig.model.input.replacement = "Other"
            reads.releaseAll()

            #expect(await start.value == .refused(LeoReplaceAllCoordinator.searchChangedMessage))
            #expect(rig.replace.confirmation == nil)
            #expect(await rig.replace.confirm() == nil)
            #expect(try sandbox.contents("a.swift") == Self.original)
            await rig.pane.release()
        }
    }

    @Test
    func aQueryChangedMidPlanWritesNothing() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let reads = LeoReplaceReadGate()
            let rig = try await Self.heldRig(sandbox, reads: reads)

            let start = Task { await rig.replace.replaceAll() }
            await reads.arrivals(1)
            rig.model.input.pattern = "Old"
            reads.releaseAll()

            #expect(await start.value == .refused(LeoReplaceAllCoordinator.searchChangedMessage))
            #expect(rig.replace.confirmation == nil)
            #expect(await rig.replace.confirm() == nil)
            #expect(try sandbox.contents("a.swift") == Self.original)
            rig.model.cancel()
            await rig.pane.release()
        }
    }

    @Test
    func aReplacementChangedBeforeConfirmingWritesNothing() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            try sandbox.file("a.swift", Self.original)
            let rig = await Support.rig(root: sandbox.root, reported: [Support.reported("a.swift", [(1, Support.old)])])
            let confirmation = try Support.confirmation(await rig.replace.replaceAll())
            #expect(confirmation.detail.contains("“\(Support.new)”"), "the sheet says what each match becomes")

            rig.model.input.replacement = "Other"

            #expect(await rig.replace.confirm() == .refused(LeoReplaceAllCoordinator.searchChangedMessage))
            #expect(try sandbox.contents("a.swift") == Self.original)
            await rig.pane.release()
        }
    }

    // MARK: Memory budget

    @Test
    func planningPastItsTextBudgetRefusesAndWritesNothing() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            for name in ["a.swift", "b.swift"] { try sandbox.file(name, Self.original) }
            let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
            let reported = ["a.swift", "b.swift"].map { Support.reported($0, [(1, Support.old)]) }
            let model = await LeoSearchTestSupport.searched(reported, pattern: Support.old, replacement: Support.new, root: sandbox.root)
            // One file's original and rewritten text fit; two don't.
            let replace = LeoReplaceAllCoordinator(
                search: model, host: .local, root: sandbox.root, store: { [weak pane] in pane?.tabs.store },
                makeAccess: { _ in LeoFileAccessor.local() }, planTextBudget: 2 * Self.original.utf8.count + 1)

            #expect(await replace.replaceAll() == .refused(LeoReplaceAllCoordinator.tooMuchTextMessage))
            #expect(replace.confirmation == nil)
            #expect(await replace.confirm() == nil)
            for name in ["a.swift", "b.swift"] { #expect(try sandbox.contents(name) == Self.original) }
            await pane.release()
        }
    }

    // MARK: Open documents match by exact bytes

    /// On a byte-exact remote, `é` precomposed and decomposed are two names. An open document
    /// whose path differs from a result's only in normalization is another file: Replace All
    /// never plans on (or edits) its buffer.
    @Test(arguments: [OpenLookAlike.symlinkSibling, .rootSibling])
    func anOpenLookAlikeDocumentIsNeverEdited(_ case: OpenLookAlike) async throws {
        let nfc = "\u{E9}"
        let nfd = "e\u{301}"
        try await withLeoFileSandbox(.local) { sandbox, _ in
            // On disk (APFS) only the open document's file exists; the coordinator sees the
            // byte-exact remote listing below.
            let root: String
            let resultPath: String
            let openPath: String
            let listing: [(String, [LeoFileEntry])]
            switch `case` {
            case .symlinkSibling:
                // The result is a regular `é.swift` (NFD); the open document is an NFC symlink.
                root = sandbox.root
                resultPath = nfd + ".swift"
                openPath = try sandbox.file(nfc + ".swift", Self.original)
                listing = [(root, [Self.entry(nfd + ".swift", .file), Self.entry(nfc + ".swift", .symlink)])]
            case .rootSibling:
                // The workspace is `<base>/é` (NFC); the open document is in its NFD sibling
                // (on APFS, the same folder: opening it by the NFD path works).
                _ = try sandbox.directory(nfc)
                _ = try sandbox.file(nfc + "/a.swift", Self.original)
                root = sandbox.root + "/" + nfc
                resultPath = "a.swift"
                openPath = sandbox.root + "/" + nfd + "/a.swift"
                listing = [(root, [Self.entry("a.swift", .file)])]
            }
            let pane = LeoRowPane(makeAccess: { _ in LeoFileAccessor.local() })
            let openID = LeoEditorFileID(host: .local, path: openPath)
            try await pane.tabs.open(openID)
            let document = try #require(pane.tabs.tab(for: openID)?.document)
            let remote = LeoByteExactFiles(listing, contents: [(root + "/" + resultPath, Self.original)])
            let model = await LeoSearchTestSupport.searched(
                [Support.reported(resultPath, [(1, Support.old)])], pattern: Support.old, replacement: Support.new, root: root)
            let replace = LeoReplaceAllCoordinator(
                search: model, host: .local, root: root, store: { [weak pane] in pane?.tabs.store }, makeAccess: { _ in remote })

            if case .confirm = await replace.replaceAll() { _ = await replace.confirm() }

            #expect(document.text == Self.original, "the look-alike's buffer is not the result's file")
            await pane.release()
        }
    }

    enum OpenLookAlike: CaseIterable, Sendable { case symlinkSibling, rootSibling }

    private static func entry(_ name: String, _ kind: LeoFileKind) -> LeoFileEntry {
        LeoFileEntry(name: name, kind: kind, size: 1, modified: .distantPast)
    }

    // MARK: Replace in This File

    @Test
    func replaceInFileRefusesAFileNotAmongTheResults() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            try sandbox.file("a.swift", Self.original)
            try sandbox.file("b.swift", Self.original)
            let rig = await Support.rig(root: sandbox.root, reported: [Support.reported("a.swift", [(1, Support.old)])])
            let other = try await rig.document("b.swift")
            let tab = try #require(rig.pane.tabs.tab(for: other.fileID))

            #expect(await rig.replace.replaceInFile(tab) == .refused(LeoReplaceAllCoordinator.notAResultMessage))
            #expect(other.text == Self.original)
            await rig.pane.release()
        }
    }

    @Test
    func replaceInFileRefusesAResultReachedThroughASymlink() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            try sandbox.file("real.swift", Self.original)
            try FileManager.default.createSymbolicLink(atPath: sandbox.path("link.swift"), withDestinationPath: sandbox.path("real.swift"))
            let rig = await Support.rig(root: sandbox.root, reported: [Support.reported("link.swift", [(1, Support.old)])])
            let linked = try await rig.document("link.swift")
            let tab = try #require(rig.pane.tabs.tab(for: linked.fileID))

            #expect(await rig.replace.replaceInFile(tab) == .refused(LeoReplaceAllCoordinator.outsideWorkspaceMessage))
            #expect(linked.text == Self.original)
            await rig.pane.release()
        }
    }
}

/// A remote that names folders and files by their exact UTF-8 bytes, as a Linux SFTP server
/// does: something APFS can't hold. Reads serve `contents`; writes are recorded, not made.
final class LeoByteExactFiles: LeoFileAccess, @unchecked Sendable {
    private let folders: [[UInt8]: [LeoFileEntry]]
    private let files: [[UInt8]: Data]
    private let lock = NSLock()
    private var recordedWrites: [String] = []

    init(_ folders: [(String, [LeoFileEntry])], contents: [(String, String)]) {
        self.folders = Dictionary(uniqueKeysWithValues: folders.map { (Array($0.0.utf8), $0.1) })
        self.files = Dictionary(uniqueKeysWithValues: contents.map { (Array($0.0.utf8), Data($0.1.utf8)) })
    }

    var writes: [String] { lock.withLock { recordedWrites } }

    func list(_ path: String) async throws -> [LeoFileEntry] {
        guard let entries = folders[Array(path.utf8)] else { throw LeoFileAccessError.notFound(path: path) }
        return entries
    }

    func stat(_ path: String) async throws -> LeoFileStat {
        guard let data = files[Array(path.utf8)] else { throw LeoFileAccessError.notFound(path: path) }
        return LeoFileStat(kind: .file, size: UInt64(data.count), modified: .distantPast, permissions: 0o644)
    }

    func homeDirectory() async throws -> String { "/home" }

    func read(_ path: String, maxBytes: UInt64) async throws -> LeoFileContents {
        LeoFileContents(data: files[Array(path.utf8)] ?? Data(), stat: try await stat(path))
    }

    func write(_ data: Data, to path: String, expecting expected: LeoFileVersion?) async throws -> LeoFileStat {
        lock.withLock { recordedWrites.append(path) }
        return LeoFileStat(kind: .file, size: UInt64(data.count), modified: .distantFuture, permissions: 0o644)
    }

    func remove(_ path: String) async throws {}
    func close() async {}
}
