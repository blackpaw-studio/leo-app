import Foundation

/// One file for `POST /api/v1/chat/uploads`, read from disk in chunks
/// instead of held in memory (`LeoChatUpload` is the in-memory flavor).
public struct LeoChatFileUpload: Equatable, Sendable {
    /// How much of the file is read at a time while building the body.
    static let chunkBytes = 1024 * 1024

    public let filename: String
    public let mime: String
    public let fileURL: URL

    public init(filename: String, mime: String, fileURL: URL) {
        self.filename = filename
        self.mime = mime
        self.fileURL = fileURL
    }

    /// The file's size on disk, without reading it.
    public func size() throws -> Int {
        try LeoChatFileIntake.size(of: fileURL)
    }

    /// Throws `tooLarge` from the size on disk alone.
    public func validated(maximumBytes: Int = LeoChatUpload.maximumBytes) throws {
        let bytes = try size()
        guard bytes <= maximumBytes else { throw LeoChatUpload.Failure.tooLarge(bytes: bytes, limit: maximumBytes) }
    }

    /// Writes the same body as `LeoChatUpload.multipartBody` to `destination`,
    /// streaming the file through a fixed-size buffer.
    public func writeMultipartBody(boundary: String, to destination: URL) throws {
        // An empty upload frames the file; its bytes slot in between.
        let framing = LeoChatUpload(filename: filename, mime: mime, data: Data()).multipartBody(boundary: boundary)
        let tail = Data("\r\n--\(boundary)--\r\n".utf8)
        let head = framing.dropLast(tail.count)

        guard FileManager.default.createFile(atPath: destination.path, contents: nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        let output = try FileHandle(forWritingTo: destination)
        let input = try FileHandle(forReadingFrom: fileURL)
        defer {
            try? output.close()
            try? input.close()
        }
        try output.write(contentsOf: head)
        while let chunk = try input.read(upToCount: Self.chunkBytes), !chunk.isEmpty {
            try output.write(contentsOf: chunk)
        }
        try output.write(contentsOf: tail)
    }
}

/// Brings a picked file into the app's own folder by copying it on disk, so
/// a large video or PDF is never held in memory.
public enum LeoChatFileIntake {
    /// Copies `source` to `destination` (creating its folder) after checking
    /// the size; throws `LeoChatUpload.Failure.tooLarge` without copying.
    @discardableResult
    public static func copy(_ source: URL, to destination: URL, maximumBytes: Int = LeoChatUpload.maximumBytes) throws -> URL {
        let bytes = try size(of: source)
        guard bytes <= maximumBytes else { throw LeoChatUpload.Failure.tooLarge(bytes: bytes, limit: maximumBytes) }
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: source, to: destination)
        return destination
    }

    /// Writes in-memory bytes (a camera shot, a pasted image) to `destination`
    /// (creating its folder) after the same cap check as `copy`.
    @discardableResult
    public static func write(_ data: Data, to destination: URL, maximumBytes: Int = LeoChatUpload.maximumBytes) throws -> URL {
        guard data.count <= maximumBytes else { throw LeoChatUpload.Failure.tooLarge(bytes: data.count, limit: maximumBytes) }
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: destination, options: .completeFileProtectionUntilFirstUserAuthentication)
        return destination
    }

    /// The size of a regular file; a folder, package or anything without a
    /// size is `notAFile`, so it can never slip under the cap as 0 bytes.
    static func size(of url: URL) throws -> Int {
        let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
        guard values.isRegularFile == true, let bytes = values.fileSize else {
            throw LeoChatUpload.Failure.notAFile(name: url.lastPathComponent)
        }
        return bytes
    }
}
