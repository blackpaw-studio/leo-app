import CryptoKit
import Foundation
import LeoKit

/// The diff a draft's comments were written against: what the message names as the scope. It is
/// saved with the draft so a review queued before a quit still says what it is about.
struct LeoReviewContext: Codable, Equatable, Sendable {
    private enum Kind: String, Codable { case allChanges, uncommitted, commit, turn }

    private var kind: Kind
    private var commit: String?
    private var turn: LeoTurnRange?
    var base: String?

    /// The scope as the diff really had it (a fallback to Uncommitted is already applied).
    init(scope: LeoDiffScope, base: String?) {
        switch scope {
        case .allChanges: (kind, commit) = (.allChanges, nil)
        case .uncommitted: (kind, commit) = (.uncommitted, nil)
        case .commit(let sha): (kind, commit) = (.commit, sha)
        case .turn(let range): (kind, commit, turn) = (.turn, nil, range)
        }
        self.base = base
    }

    var scope: LeoDiffScope {
        switch kind {
        case .allChanges: .allChanges
        case .uncommitted: .uncommitted
        case .commit: commit.map { .commit($0) } ?? .uncommitted
        case .turn: turn.map { .turn($0) } ?? .uncommitted
        }
    }
}

/// A reviewer's unsent work for one agent: its comments, the overall note, and whether the review
/// is waiting for the machine to come back.
struct LeoReviewDraft: Codable, Equatable, Sendable {
    var comments: [LeoReviewComment] = []
    var note = ""
    var queued = false
    /// What the comments were written against; nil for a draft saved before this was recorded.
    var context: LeoReviewContext?

    /// A note of only whitespace says nothing.
    var hasNote: Bool { !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var isEmpty: Bool { comments.isEmpty && !hasNote }

    /// What a restart restores: a box with nothing typed in it is not worth bringing back.
    func droppingEmptyBoxes() -> LeoReviewDraft {
        var out = self
        out.comments = comments.compactMap { comment in
            func isBlank(_ text: String) -> Bool { text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
            var kept = comment
            if kept.state == .draft { return isBlank(kept.body) ? nil : kept }
            if let words = kept.pendingBody, isBlank(words) { kept.pendingBody = nil }
            return kept
        }
        return out
    }
}

enum LeoReviewDraftError: Error, Equatable {
    /// The file exists but could not be read, or a write failed.
    case unreadable(String)
    /// The file is not a draft. It was moved aside so a later save doesn't overwrite it.
    case corrupt(String)
}

/// Drafts as JSON files, one per (host, agent): `<directory>/<host>/<agent>.json`, each name the
/// percent-encoding of its key alone. A name from the user or the network never reaches the file
/// system as written, so `..`, `/` and NUL can't leave `directory`. Writes are atomic.
struct LeoReviewDraftStore: Sendable {
    /// `Application Support/<bundle id>/Review`.
    let directory: URL

    private static let version = 1
    /// The encoded key is cut to this, to stay under the 255-byte file name limit with the hash and `.json`.
    private static let maxStem = 120
    private static let hashLength = 16

    /// The store under Application Support for `bundleID`. Without an Application Support folder
    /// it falls back to the temporary directory, so drafts last the session at least.
    static func live(bundleID: String, fileManager: FileManager = .default) -> LeoReviewDraftStore {
        let support = (try? fileManager.url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true))
            ?? fileManager.temporaryDirectory
        return LeoReviewDraftStore(
            directory: support.appendingPathComponent(encode(bundleID), isDirectory: true).appendingPathComponent("Review", isDirectory: true))
    }

    private struct Envelope: Codable {
        var version: Int
        var draft: LeoReviewDraft
        /// Whose draft this is, so a launch can find the queued ones without decoding file names
        /// (a long name is cut in the file's). Absent from files written before this was recorded.
        var host: String?
        var agent: String?
    }

    /// Whose draft a file holds.
    struct Key: Equatable, Hashable, Sendable {
        var host: String
        var agent: String
    }

    /// Letters, digits, `-` and `_` stay; every other byte is `%XX`; then `~` and a short hash of
    /// the raw key. So `.`, `/`, NUL and `%` never appear raw, two keys never encode alike, and two
    /// keys that differ only in case (one file on a case-insensitive volume) still get different names.
    static func encode(_ key: String) -> String {
        let kept = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789-_".utf8)
        var out = ""
        for byte in key.utf8 { out += kept.contains(byte) ? String(UnicodeScalar(byte)) : String(format: "%%%02X", byte) }
        let digest = SHA256.hash(data: Data(key.utf8)).map { String(format: "%02x", $0) }.joined()
        return String(out.prefix(maxStem)) + "~" + digest.prefix(hashLength)
    }

    func url(host: String, agent: String) -> URL {
        directory.appendingPathComponent(Self.encode(host), isDirectory: true)
            .appendingPathComponent(Self.encode(agent) + ".json", isDirectory: false)
    }

    /// The saved draft, or an empty one when there is none.
    func load(host: String, agent: String) throws -> LeoReviewDraft {
        let url = try checked(url(host: host, agent: agent))
        let data: Data
        do { data = try Data(contentsOf: url) } catch let error as CocoaError where error.code == .fileReadNoSuchFile || error.code == .fileNoSuchFile {
            return LeoReviewDraft()
        } catch {
            throw LeoReviewDraftError.unreadable(error.localizedDescription)
        }
        do {
            return try JSONDecoder().decode(Envelope.self, from: data).draft
        } catch {
            let aside = url.appendingPathExtension("corrupt")
            try? FileManager.default.removeItem(at: aside)
            try? FileManager.default.moveItem(at: url, to: aside)
            throw LeoReviewDraftError.corrupt(error.localizedDescription)
        }
    }

    /// Writes the draft atomically; an empty one removes the file instead.
    func save(_ draft: LeoReviewDraft, host: String, agent: String) throws {
        let url = try checked(url(host: host, agent: agent))
        let fileManager = FileManager.default
        do {
            if draft.isEmpty {
                guard fileManager.fileExists(atPath: url.path) else { return }
                try fileManager.removeItem(at: url)
                return
            }
            try fileManager.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(Envelope(version: Self.version, draft: draft, host: host, agent: agent)).write(to: url, options: .atomic)
        } catch {
            throw LeoReviewDraftError.unreadable(error.localizedDescription)
        }
    }

    /// The drafts waiting to be sent: whose they are, in no particular order. A file that can't be
    /// read or named is skipped (loading that draft reports it).
    func queued() -> [Key] {
        let fileManager = FileManager.default
        let hosts = (try? fileManager.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        return hosts.flatMap { hostDirectory -> [Key] in
            let files = (try? fileManager.contentsOfDirectory(at: hostDirectory, includingPropertiesForKeys: nil)) ?? []
            return files.filter { $0.pathExtension == "json" }.compactMap { file in
                guard let data = try? Data(contentsOf: file), let envelope = try? JSONDecoder().decode(Envelope.self, from: data),
                    envelope.draft.queued,
                    let key = Self.key(of: envelope, hostName: hostDirectory.lastPathComponent, fileName: file.deletingPathExtension().lastPathComponent)
                else { return nil }
                return key
            }
        }
    }

    private static func key(of envelope: Envelope, hostName: String, fileName: String) -> Key? {
        if let host = envelope.host, let agent = envelope.agent { return Key(host: host, agent: agent) }
        guard let host = decode(hostName), let agent = decode(fileName) else { return nil }
        return Key(host: host, agent: agent)
    }

    /// Undoes `encode` for a name that was not cut short; nil for one that was (or isn't ours).
    private static func decode(_ stem: String) -> String? {
        guard let tilde = stem.lastIndex(of: "~") else { return nil }
        var bytes: [UInt8] = []
        var rest = stem[..<tilde][...]
        while let first = rest.popFirst() {
            guard first == "%" else {
                guard let ascii = first.asciiValue else { return nil }
                bytes.append(ascii)
                continue
            }
            guard rest.count >= 2, let byte = UInt8(rest.prefix(2), radix: 16) else { return nil }
            bytes.append(byte)
            rest = rest.dropFirst(2)
        }
        guard let key = String(bytes: bytes, encoding: .utf8), encode(key) == stem else { return nil }
        return key
    }

    /// Defence in depth: whatever the encoding did, the file is inside `directory`.
    private func checked(_ url: URL) throws -> URL {
        let root = directory.standardizedFileURL.path
        guard url.standardizedFileURL.path.hasPrefix(root + "/") else {
            throw LeoReviewDraftError.unreadable("The draft path leaves the review folder")
        }
        return url
    }
}
