import Foundation
import Testing

@testable import Ghostty
@testable import LeoKit

/// A bounded listing over SFTP stops reading a directory at its budget and closes the handle,
/// however many entries the server would go on sending.
struct LeoSFTPDirectoryBudgetTests {
    @Test func aBoundedListingStopsReadingAtTheCapAndClosesTheHandle() async throws {
        let server = LeoEndlessDirectoryServer(batch: 100, eofAfter: 200)
        let access = LeoFileAccessor.sftp(launcher: server, options: .init())

        let listing = try await access.list("/d", within: LeoListingBudget(entries: 250, nameBytes: 1 << 20))

        #expect(listing.entries.count == 250)
        #expect(listing.isTruncated)
        #expect(server.counts.readdirs <= 3, "only the batches holding the budget, plus one, are read")
        #expect(server.counts.closes == 1)
        await access.close()
    }

    @Test func aBoundedListingStopsAtItsNameByteBudget() async throws {
        let server = LeoEndlessDirectoryServer(batch: 100, eofAfter: 200)
        let access = LeoFileAccessor.sftp(launcher: server, options: .init())

        // The first batch holds 293 bytes of names: the budget runs out inside it.
        let listing = try await access.list("/d", within: LeoListingBudget(entries: 20_000, nameBytes: 200))

        #expect(listing.isTruncated)
        #expect(listing.entries.reduce(0) { $0 + $1.name.utf8.count } <= 200)
        #expect(server.counts.readdirs == 1)
        #expect(server.counts.closes == 1)
        await access.close()
    }

    @Test func aDirectoryWithinBudgetIsListedWhole() async throws {
        let server = LeoEndlessDirectoryServer(batch: 100, eofAfter: 2)
        let access = LeoFileAccessor.sftp(launcher: server, options: .init())

        let listing = try await access.list("/d", within: LeoListingBudget(entries: 200, nameBytes: 1 << 20))

        #expect(listing.entries.count == 200)
        #expect(!listing.isTruncated)
        #expect(server.counts.closes == 1)
        await access.close()
    }
}

/// Serves one directory, `/d`, whose READDIR answers `batch` names at a time (`.`, `..`, then
/// `fN`) and reaches EOF only after `eofAfter` batches. Counts READDIR and CLOSE requests.
final class LeoEndlessDirectoryServer: LeoSFTPLaunching, @unchecked Sendable {
    struct Counts {
        var readdirs = 0
        var closes = 0
    }

    private let batch: Int
    private let eofAfter: Int
    private let lock = NSLock()
    private var recorded = Counts()

    init(batch: Int, eofAfter: Int) {
        self.batch = batch
        self.eofAfter = eofAfter
    }

    var counts: Counts { lock.withLock { recorded } }

    func launch() throws -> LeoSFTPChannel {
        let requests = Pipe()
        let replies = Pipe()
        Thread.detachNewThread { [self] in serve(requests: requests, replies: replies) }
        return LeoSFTPChannel(fromServer: replies.fileHandleForReading, toServer: requests.fileHandleForWriting) {
            try? requests.fileHandleForWriting.close()
        }
    }

    private func serve(requests: Pipe, replies: Pipe) {
        var framer = LeoSFTPFramer()
        defer { try? replies.fileHandleForWriting.close() }
        var sent = 0
        while true {
            let chunk = requests.fileHandleForReading.availableData
            guard !chunk.isEmpty else { return }
            framer.append(chunk)
            while let packet = try? framer.nextPacket() {
                guard let reply = try? reply(to: packet, sent: &sent) else { return }
                var framed = LeoSFTPWriter()
                framed.string(reply)
                replies.fileHandleForWriting.write(framed.data)
            }
        }
    }

    private func reply(to packet: Data, sent: inout Int) throws -> Data {
        var reader = LeoSFTPReader(packet)
        let type = try reader.byte()
        var body = LeoSFTPWriter()
        if type == LeoSFTPPacketType.initialize.rawValue {
            body.byte(LeoSFTPPacketType.version.rawValue)
            body.uint32(3)
            return body.data
        }
        let id = try reader.uint32()
        switch LeoSFTPPacketType(rawValue: type) {
        case .stat, .lstat:
            body.byte(LeoSFTPPacketType.attrs.rawValue)
            body.uint32(id)
            Self.attributes(mode: 0o040755, into: &body)
        case .opendir:
            body.byte(LeoSFTPPacketType.handle.rawValue)
            body.uint32(id)
            body.string(Data("d".utf8))
        case .readdir:
            let batchIndex = lock.withLock {
                recorded.readdirs += 1
                return recorded.readdirs
            }
            guard batchIndex <= eofAfter else { return Self.status(id: id, code: 1) }
            body.byte(LeoSFTPPacketType.name.rawValue)
            body.uint32(id)
            let names = (batchIndex == 1 ? [".", ".."] : []) + (0..<batch).map { "f\(sent + $0)" }
            sent += batch
            body.uint32(UInt32(names.count))
            for name in names {
                body.string(name)
                body.string(name)
                Self.attributes(mode: 0o100644, into: &body)
            }
        case .close:
            lock.withLock { recorded.closes += 1 }
            return Self.status(id: id, code: 0)
        default:
            return Self.status(id: id, code: 0)
        }
        return body.data
    }

    private static func attributes(mode: UInt32, into body: inout LeoSFTPWriter) {
        body.uint32(LeoSFTPAttributes.sizeFlag | LeoSFTPAttributes.permissionsFlag | LeoSFTPAttributes.timesFlag)
        body.uint64(0)
        body.uint32(mode)
        body.uint32(0)
        body.uint32(0)
    }

    private static func status(id: UInt32, code: UInt32) -> Data {
        var body = LeoSFTPWriter()
        body.byte(LeoSFTPPacketType.status.rawValue)
        body.uint32(id)
        body.uint32(code)
        body.string("")
        body.string("")
        return body.data
    }
}
