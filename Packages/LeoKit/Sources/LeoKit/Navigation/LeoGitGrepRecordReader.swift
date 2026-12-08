import Foundation

/// One record of `git grep -n --column -z`: `path NUL line NUL column NUL text LF`.
struct LeoGitGrepRecord {
    let path: [UInt8]
    let line: Int
    let column: Int
    let text: [UInt8]
}

/// Frames `git grep -z` output arriving in arbitrary chunks into records. Consumed bytes are
/// dropped once per chunk, not once per record.
struct LeoGitGrepRecordReader {
    private var buffer: [UInt8] = []

    var hasPartialRecord: Bool { !buffer.isEmpty }

    /// Drops a record cut off by stopping the stream early.
    mutating func discardPartialRecord() {
        buffer = []
    }

    mutating func consume(_ chunk: Data) throws -> [LeoGitGrepRecord] {
        buffer.append(contentsOf: chunk)
        var start = 0
        defer { buffer.removeSubrange(..<start) }
        var records: [LeoGitGrepRecord] = []
        while let record = try next(from: &start) { records.append(record) }
        return records
    }

    private func next(from start: inout Int) throws -> LeoGitGrepRecord? {
        var nuls: [Int] = []
        var index = start
        while index < buffer.count, nuls.count < 3 {
            if buffer[index] == 0 { nuls.append(index) }
            index += 1
        }
        guard nuls.count == 3, let end = buffer[(nuls[2] + 1)...].firstIndex(of: UInt8(ascii: "\n")) else { return nil }
        guard let line = Int(String(lossyUTF8: buffer[(nuls[0] + 1)..<nuls[1]])),
            let column = Int(String(lossyUTF8: buffer[(nuls[1] + 1)..<nuls[2]]))
        else { throw LeoGitParseError.malformed("git grep line or column is not a number") }
        let record = LeoGitGrepRecord(
            path: Array(buffer[start..<nuls[0]]), line: line, column: column, text: Array(buffer[(nuls[2] + 1)..<end]))
        start = end + 1
        return record
    }
}
