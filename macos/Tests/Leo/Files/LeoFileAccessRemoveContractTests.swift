import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// The shared `LeoFileAccess.remove` contract: regular files only. Runs once per backend, so the
/// SFTP accessor refuses folders and links exactly as the local one does.
@Suite(.hostOnly, LeoSSHEndToEnd.trait)
struct LeoFileAccessRemoveContractTests {
    @Test(arguments: LeoFileBackendKind.allCases)
    func removesARegularFileAndNothingElse(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let doomed = try sandbox.file("doomed.txt", "bye")
            _ = try sandbox.file("keep.txt", "stay")

            try await access.remove(doomed)

            #expect(try sandbox.names() == ["keep.txt"])
        }
    }

    @Test(arguments: LeoFileBackendKind.allCases)
    func refusesAFolderAndKeepsItsContents(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let folder = try sandbox.directory("folder")
            _ = try sandbox.file("folder/inner.txt", "inner")

            await #expect(throws: LeoFileAccessError.isADirectory(path: folder)) { try await access.remove(folder) }

            #expect(try sandbox.contents("folder/inner.txt") == "inner")
        }
    }

    @Test(arguments: LeoFileBackendKind.allCases)
    func refusesASymlinkAndKeepsTheLinkAndItsTarget(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let target = try sandbox.file("target.txt", "target")
            let link = try sandbox.symlink("link", to: target)

            await #expect(throws: LeoFileAccessError.self) { try await access.remove(link) }

            #expect(try sandbox.contents("target.txt") == "target")
            #expect(try sandbox.names() == ["link", "target.txt"])
        }
    }

    @Test(arguments: LeoFileBackendKind.allCases)
    func aMissingFileIsNotFound(_ kind: LeoFileBackendKind) async throws {
        try await withLeoFileSandbox(kind) { sandbox, access in
            let missing = sandbox.path("nope.txt")
            await #expect(throws: LeoFileAccessError.notFound(path: missing)) { try await access.remove(missing) }
        }
    }
}
