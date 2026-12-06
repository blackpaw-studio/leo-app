#if os(macOS)
import Foundation
import Testing

@testable import LeoKit

/// `LeoFileAccess.remove` on the local backend: regular files only.
struct LeoFileAccessRemoveTests {
    @Test func removesARegularFile() async throws {
        let temp = try LeoTempDirectory()
        let path = temp.url.appendingPathComponent("a.txt").path
        try "a".write(toFile: path, atomically: true, encoding: .utf8)
        try await LeoFileAccessor.local().remove(path)
        #expect(!FileManager.default.fileExists(atPath: path))
    }

    @Test func refusesADirectoryAndLeavesItsContents() async throws {
        let temp = try LeoTempDirectory()
        let directory = temp.url.appendingPathComponent("d").path
        try FileManager.default.createDirectory(atPath: directory, withIntermediateDirectories: true)
        try "a".write(toFile: directory + "/a.txt", atomically: true, encoding: .utf8)
        await #expect(throws: LeoFileAccessError.isADirectory(path: directory)) {
            try await LeoFileAccessor.local().remove(directory)
        }
        #expect(FileManager.default.fileExists(atPath: directory + "/a.txt"))
    }

    @Test func refusesASymlinkAndLeavesBothTheLinkAndItsTarget() async throws {
        let temp = try LeoTempDirectory()
        let target = temp.url.appendingPathComponent("target.txt").path
        let link = temp.url.appendingPathComponent("link").path
        try "a".write(toFile: target, atomically: true, encoding: .utf8)
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: target)
        await #expect(throws: LeoFileAccessError.self) { try await LeoFileAccessor.local().remove(link) }
        #expect(FileManager.default.fileExists(atPath: target))
        #expect((try? FileManager.default.destinationOfSymbolicLink(atPath: link)) == target)
    }

    @Test func aMissingFileIsNotFound() async throws {
        let temp = try LeoTempDirectory()
        let path = temp.url.appendingPathComponent("nope").path
        await #expect(throws: LeoFileAccessError.notFound(path: path)) { try await LeoFileAccessor.local().remove(path) }
    }

    @Test func aRelativePathIsInvalid() async throws {
        await #expect(throws: LeoFileAccessError.invalidPath("a.txt")) { try await LeoFileAccessor.local().remove("a.txt") }
    }

    @Test func aClosedAccessRefusesRemoval() async throws {
        let temp = try LeoTempDirectory()
        let path = temp.url.appendingPathComponent("a.txt").path
        try "a".write(toFile: path, atomically: true, encoding: .utf8)
        let access = LeoFileAccessor.local()
        await access.close()
        await #expect(throws: LeoFileAccessError.closed) { try await access.remove(path) }
        #expect(FileManager.default.fileExists(atPath: path))
    }
}
#endif
