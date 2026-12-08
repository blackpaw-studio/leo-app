import Foundation

@testable import Ghostty
@testable import LeoKit

/// One file's matches as rg reports them: each line with its UTF-8 byte ranges.
struct LeoRgFile {
    var path: String
    var lines: [(number: Int, text: String, bytes: [Range<Int>])]
    /// Set for a name that isn't UTF-8: rg reports it as bytes, not text.
    var pathBytes: [UInt8]?
}

/// Answers every `rg` with the same `--json` output: the system boundary the search model
/// runs through, scripted.
struct LeoScriptedRipgrepRunner: LeoCommandRunner {
    let output: Data

    init(_ files: [LeoRgFile], searched: Int = 12) {
        output = Self.json(files, searched: searched)
    }

    func run(_ command: LeoCommand) async throws(LeoCommandError) -> LeoCommandResult {
        guard command.argv.first == "rg" else { return LeoCommandResult(status: 1, stdout: Data(), stderr: "") }
        return LeoCommandResult(status: 0, stdout: output, stderr: "")
    }

    static func json(_ files: [LeoRgFile], searched: Int) -> Data {
        var records: [[String: Any]] = []
        for file in files {
            let path: [String: Any] = file.pathBytes.map { ["bytes": Data($0).base64EncodedString()] } ?? ["text": file.path]
            records.append(["type": "begin", "data": ["path": path]])
            for line in file.lines {
                records.append(["type": "match", "data": [
                    "path": path, "lines": ["text": line.text + "\n"], "line_number": line.number,
                    "submatches": line.bytes.map { ["start": $0.lowerBound, "end": $0.upperBound] },
                ]])
            }
            records.append(["type": "end", "data": ["path": path]])
        }
        records.append(["type": "summary", "data": ["stats": ["searches": searched]]])
        var output = Data()
        for record in records {
            // swiftlint:disable:next force_try
            output.append(try! JSONSerialization.data(withJSONObject: record))
            output.append(UInt8(ascii: "\n"))
        }
        return output
    }
}

@MainActor
enum LeoSearchTestSupport {
    /// A row's search over `files`, searching at once (no debounce wait).
    static func model(_ files: [LeoRgFile], root: String = "/ws") -> LeoProjectSearchModel {
        let workspace = LeoGitWorkspace(
            runner: LeoScriptedRipgrepRunner(files), directory: root, versionCache: LeoGitVersionCache(), sleep: { _ in })
        // A clock that stands still: the footer's elapsed time is exactly zero.
        let start = ContinuousClock.now
        return LeoProjectSearchModel(
            workspace: workspace, hostID: "local", machineName: "Dionysus", sleep: { _ in }, now: { start },
            locale: Locale(identifier: "en_US"))
    }

    /// `model` with `pattern` typed and its search finished.
    static func searched(
        _ files: [LeoRgFile], pattern: String, replacement: String = "", root: String = "/ws"
    ) async -> LeoProjectSearchModel {
        let model = model(files, root: root)
        model.input.pattern = pattern
        model.input.replacement = replacement
        model.submit()
        await model.settled()
        return model
    }

    /// The byte range of the first `needle` in `text`.
    static func bytes(of needle: String, in text: String) -> Range<Int> {
        let start = text.utf8.count - (text.range(of: needle).map { String(text[$0.lowerBound...]) } ?? "").utf8.count
        return start..<(start + needle.utf8.count)
    }
}

/// Holds reads of one file until `open()`, so two opens can finish out of order.
final class LeoReadGate: @unchecked Sendable {
    private let lock = NSLock()
    private let suffix: String
    private var isOpen = false
    private var waiters: [CheckedContinuation<Void, Never>] = []

    init(holding suffix: String) { self.suffix = suffix }

    /// Whether a read of the held file is waiting.
    var isWaiting: Bool { lock.withLock { !waiters.isEmpty } }

    func enter(_ path: String) async {
        guard path.hasSuffix(suffix) else { return }
        await withCheckedContinuation { continuation in
            let resume = lock.withLock { () -> Bool in
                if isOpen { return true }
                waiters.append(continuation)
                return false
            }
            if resume { continuation.resume() }
        }
    }

    func open() {
        let all = lock.withLock { () -> [CheckedContinuation<Void, Never>] in
            isOpen = true
            defer { waiters = [] }
            return waiters
        }
        for continuation in all { continuation.resume() }
    }
}

/// Local file access whose reads of the gate's file wait for it.
struct LeoPathGatedAccess: LeoFileAccess {
    let base: any LeoFileAccess
    let gate: LeoReadGate

    func list(_ path: String) async throws -> [LeoFileEntry] { try await base.list(path) }
    func stat(_ path: String) async throws -> LeoFileStat { try await base.stat(path) }
    func homeDirectory() async throws -> String { try await base.homeDirectory() }
    func read(_ path: String, maxBytes: UInt64) async throws -> LeoFileContents {
        await gate.enter(path)
        return try await base.read(path, maxBytes: maxBytes)
    }
    func read(_ path: String, into sink: any LeoFileByteSink) async throws -> LeoFileStat {
        await gate.enter(path)
        return try await base.read(path, into: sink)
    }
    func write(_ data: Data, to path: String, expecting expected: LeoFileVersion?) async throws -> LeoFileStat {
        try await base.write(data, to: path, expecting: expected)
    }
    func create(at path: String, from source: any LeoFileByteSource) async throws -> LeoFileStat {
        try await base.create(at: path, from: source)
    }
    func remove(_ path: String) async throws { try await base.remove(path) }
    func close() async { await base.close() }
}
