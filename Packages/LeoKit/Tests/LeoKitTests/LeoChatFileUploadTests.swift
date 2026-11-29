import Foundation
import Testing

@testable import LeoKit

struct LeoChatFileUploadTests {
    private static func scratch(_ bytes: [UInt8], name: String = "a.bin") throws -> URL {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let url = folder.appending(path: name)
        try Data(bytes).write(to: url)
        return url
    }

    // MARK: Picking: copy, never read whole

    @Test func intakeCopiesTheFileAndLeavesTheSource() throws {
        let source = try Self.scratch([1, 2, 3])
        let destination = URL.temporaryDirectory.appending(path: UUID().uuidString).appending(path: "copy.bin")

        let copied = try LeoChatFileIntake.copy(source, to: destination)

        #expect(copied == destination)
        #expect(try Data(contentsOf: destination) == Data([1, 2, 3]))
        #expect(FileManager.default.fileExists(atPath: source.path))
    }

    @Test func intakeRefusesAnOversizeFileBeforeCopyingIt() throws {
        let source = try Self.scratch([1, 2])
        let destination = URL.temporaryDirectory.appending(path: UUID().uuidString).appending(path: "copy.bin")

        #expect(throws: LeoChatUpload.Failure.tooLarge(bytes: 2, limit: 1)) {
            try LeoChatFileIntake.copy(source, to: destination, maximumBytes: 1)
        }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }

    private static func scratchFolder(named name: String = "Album") throws -> URL {
        let url = URL.temporaryDirectory.appending(path: UUID().uuidString, directoryHint: .isDirectory).appending(path: name, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        try Data([1, 2, 3]).write(to: url.appending(path: "inside.bin"))
        return url
    }

    @Test func intakeRefusesAFolderWithoutCopyingIt() throws {
        let folder = try Self.scratchFolder()
        let destination = URL.temporaryDirectory.appending(path: UUID().uuidString).appending(path: "Album")

        #expect(throws: LeoChatUpload.Failure.notAFile(name: "Album")) { try LeoChatFileIntake.copy(folder, to: destination) }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
    }

    @Test func aFolderUploadIsRefusedBeforeTheTransport() async throws {
        let transport = FileFake()
        let upload = LeoChatFileUpload(filename: "Album", mime: "application/octet-stream", fileURL: try Self.scratchFolder())

        await #expect(throws: LeoChatUpload.Failure.notAFile(name: "Album")) {
            try await LeoChatHTTPClient(transport: transport).upload(file: upload)
        }
        #expect(await transport.sent.isEmpty)
    }

    @Test func aFolderErrorSaysSo() {
        #expect(LeoChatUpload.Failure.notAFile(name: "Album").errorDescription == "Album is a folder, not a file.")
    }

    @Test func intakeWriteStoresBytesAndCreatesTheFolder() throws {
        let destination = URL.temporaryDirectory.appending(path: UUID().uuidString).appending(path: "Photo.jpg")

        let written = try LeoChatFileIntake.write(Data([4, 5, 6]), to: destination)

        #expect(written == destination)
        #expect(try Data(contentsOf: destination) == Data([4, 5, 6]))
    }

    @Test func intakeWriteRefusesOversizeBytesWithoutWriting() {
        let folder = URL.temporaryDirectory.appending(path: UUID().uuidString)
        let destination = folder.appending(path: "Photo.jpg")

        #expect(throws: LeoChatUpload.Failure.tooLarge(bytes: 2, limit: 1)) {
            try LeoChatFileIntake.write(Data(count: 2), to: destination, maximumBytes: 1)
        }
        #expect(!FileManager.default.fileExists(atPath: destination.path))
        #expect(!FileManager.default.fileExists(atPath: folder.path))
    }

    // MARK: Uploading: stream from the file

    @Test func aFileUploadOverTheCapIsRefusedFromItsSizeAlone() throws {
        let upload = LeoChatFileUpload(filename: "a", mime: "application/octet-stream", fileURL: try Self.scratch([1, 2]))
        #expect(throws: LeoChatUpload.Failure.tooLarge(bytes: 2, limit: 1)) { try upload.validated(maximumBytes: 1) }
    }

    @Test func theStreamedBodyMatchesTheInMemoryBody() throws {
        let payload = [UInt8](repeating: 7, count: 3 * 1024 * 1024 + 5)
        let url = try Self.scratch(payload, name: "clip.mp4")
        let bodyFile = url.deletingLastPathComponent().appending(path: "body")

        try LeoChatFileUpload(filename: "clip.mp4", mime: "video/mp4", fileURL: url).writeMultipartBody(boundary: "B", to: bodyFile)

        let expected = LeoChatUpload(filename: "clip.mp4", mime: "video/mp4", data: Data(payload)).multipartBody(boundary: "B")
        #expect(try Data(contentsOf: bodyFile) == expected)
    }

    @Test func theClientSendsAFileUploadAsAFileNotAsMemory() async throws {
        let transport = FileFake()
        let url = try Self.scratch([1, 2, 3], name: "a.pdf")
        let upload = LeoChatFileUpload(filename: "a.pdf", mime: "application/pdf", fileURL: url)

        let attachment = try await LeoChatHTTPClient(transport: transport, boundary: "B0UND").upload(file: upload)

        #expect(attachment.id == "att1")
        let sent = try #require(await transport.sent.first)
        #expect(sent.request.path == "/api/v1/chat/uploads")
        #expect(sent.request.body == nil)
        #expect(sent.request.contentType == "multipart/form-data; boundary=B0UND")
        #expect(sent.body == LeoChatUpload(filename: "a.pdf", mime: "application/pdf", data: Data([1, 2, 3])).multipartBody(boundary: "B0UND"))
    }

    @Test func aTransportWithoutFileSupportStillUploads() async throws {
        let transport = FakeWebTransport(responses: [200: #"{"ok":true,"data":{"id":"att1","filename":"a","mime":"x","bytes":1}}"#])
        let upload = LeoChatFileUpload(filename: "a", mime: "x", fileURL: try Self.scratch([9]))
        _ = try await LeoChatHTTPClient(transport: transport, boundary: "B").upload(file: upload)
        #expect(await transport.requests.first?.body == LeoChatUpload(filename: "a", mime: "x", data: Data([9])).multipartBody(boundary: "B"))
    }

    @Test func anOversizeFileNeverReachesTheTransport() async throws {
        let transport = FileFake()
        let upload = LeoChatFileUpload(filename: "a", mime: "x", fileURL: try Self.scratch([1, 2]))
        await #expect(throws: LeoChatUpload.Failure.tooLarge(bytes: 2, limit: 1)) {
            try await LeoChatHTTPClient(transport: transport).upload(file: upload, maximumBytes: 1)
        }
        #expect(await transport.sent.isEmpty)
    }
}

private actor FileFake: LeoChatFileTransport {
    private(set) var sent: [(request: LeoHTTPRequest, body: Data)] = []

    func send(_ request: LeoHTTPRequest, timeout _: TimeInterval) async throws -> LeoHTTPResponse {
        LeoHTTPResponse(status: 500, body: Data())
    }

    func send(_ request: LeoHTTPRequest, bodyFile: URL, timeout _: TimeInterval) async throws -> LeoHTTPResponse {
        sent.append((request, try Data(contentsOf: bodyFile)))
        return LeoHTTPResponse(status: 200, body: Data(#"{"ok":true,"data":{"id":"att1","filename":"a.pdf","mime":"application/pdf","bytes":3}}"#.utf8))
    }
}
