import AppKit
import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// File ▸ Save (⌘S) while the file is in conflict or deleted: the banner
/// flashes (it is what blocks the save), nothing is written, and the Mac
/// doesn't beep.
@MainActor
struct LeoEditorMenuActionsTests {
    private func open(_ sandbox: LeoFileSandbox) async throws -> LeoEditorDocument {
        let path = try sandbox.file("a.txt", "one")
        return try await LeoEditorDocument.open(LeoEditorFileID(host: .local, path: path), access: LeoFileAccessor.local(), policy: .default)
    }

    @Test func commandSWhileConflictedFlashesNoWrite() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let document = try await open(sandbox)
            document.edit("mine")
            try sandbox.file("a.txt", "theirs, longer")
            #expect(await document.checkDisk() == .conflict)
            var flashes = 0
            var beeps = 0

            await LeoEditorSaveCommand.run(document, flash: { flashes += 1 }, beep: { beeps += 1 })

            #expect(flashes == 1)
            #expect(beeps == 0)
            #expect(try sandbox.contents("a.txt") == "theirs, longer")
            #expect(document.diskState == .changed)
        }
    }

    @Test func commandSWhileDeletedFlashesNoWrite() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let document = try await open(sandbox)
            document.edit("mine")
            try FileManager.default.removeItem(atPath: sandbox.path("a.txt"))
            #expect(await document.checkDisk() == .deleted)
            var (flashes, beeps) = (0, 0)

            await LeoEditorSaveCommand.run(document, flash: { flashes += 1 }, beep: { beeps += 1 })

            #expect(flashes == 1)
            #expect(beeps == 0)
            #expect(!FileManager.default.fileExists(atPath: sandbox.path("a.txt")))
        }
    }

    /// An ordinary save neither flashes nor beeps; a read-only file still beeps.
    @Test func commandSOtherwiseKeepsItsBehaviour() async throws {
        try await withLeoFileSandbox(.local) { sandbox, _ in
            let document = try await open(sandbox)
            document.edit("mine")
            var (flashes, beeps) = (0, 0)

            await LeoEditorSaveCommand.run(document, flash: { flashes += 1 }, beep: { beeps += 1 })

            #expect(try sandbox.contents("a.txt") == "mine")
            #expect((flashes, beeps) == (0, 0))

            let path = sandbox.path("latin1.txt")
            try Data([0x63, 0x61, 0x66, 0xE9]).write(to: URL(fileURLWithPath: path))
            let readOnly = try await LeoEditorDocument.open(
                LeoEditorFileID(host: .local, path: path), access: LeoFileAccessor.local(), policy: .default
            )
            await LeoEditorSaveCommand.run(readOnly, flash: { flashes += 1 }, beep: { beeps += 1 })
            #expect((flashes, beeps) == (0, 1))
        }
    }
}
