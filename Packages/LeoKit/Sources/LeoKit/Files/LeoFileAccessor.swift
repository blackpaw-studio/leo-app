import Foundation

/// The raw filesystem operations `LeoFileAccessor` composes. A backend maps
/// its native failures to `LeoFileAccessError` and does nothing else:
/// validation, kind checks, conflict checks, symlink handling and ordering
/// all live in `LeoFileAccessor`, so local and remote cannot drift apart.
public protocol LeoFileAccessBackend: Sendable {
    /// Follows symlinks.
    func stat(_ path: String) async throws -> LeoFileStat
    /// Describes a symlink itself.
    func lstat(_ path: String) async throws -> LeoFileStat
    /// Canonical absolute path with every symlink resolved. `path` exists.
    func realpath(_ path: String) async throws -> String
    /// The user's home directory, absolute.
    func homeDirectory() async throws -> String
    /// Unordered; may include `.` and `..`; entries described via `lstat`.
    func entries(of directory: String) async throws -> [LeoFileEntry]
    /// `entries(of:)`, stopping once more than `budget` has been read.
    func entries(of directory: String, within budget: LeoListingBudget) async throws -> LeoBoundedListing
    /// The file's bytes, stopping once more than `limit` have been read.
    func contents(of path: String, limit: UInt64) async throws -> Data
    /// Pushes the bytes of the regular file at `path` into `sink`, at most
    /// one read window at a time.
    func stream(_ path: String, into sink: any LeoFileByteSink) async throws
    /// Creates `path` exclusively (failing if it exists), writes `source`
    /// (pulled one bounded chunk at a time), and sets exactly `permissions`
    /// when non-nil (otherwise the host's default for a new file). After an exclusive OPEN succeeds, an ordinary write
    /// failure removes this uploader-owned private path. A disconnect may
    /// retain it because the server's last completed operation is uncertain.
    func create(_ path: String, from source: any LeoFileByteSource, permissions: UInt16?) async throws
    /// Atomically moves a fully written `source` into an absent
    /// `destination`, failing rather than replacing anything there.
    func publishExclusive(_ destination: String, with source: String) async throws
    func remove(_ path: String) async throws
    /// Makes the one directory `path` (its parent exists), with exactly
    /// `permissions` when non-nil. Fails if `path` exists.
    func makeDirectory(_ path: String, permissions: UInt16?) async throws
    /// Moves `source` over `destination`, replacing it. On failure, removes
    /// `source` unless that could lose the only copy of the data.
    func replace(_ destination: String, with source: String) async throws
    /// Releases any connection. Final: a later call fails as `.closed`.
    func close() async
}

extension LeoFileAccessBackend {
    public func close() async {}

    /// Reads the whole directory, then trims it: right for local disk, not for a remote host.
    public func entries(of directory: String, within budget: LeoListingBudget) async throws -> LeoBoundedListing {
        budget.apply(to: try await entries(of: directory))
    }

    public func stream(_ path: String, into sink: any LeoFileByteSink) async throws {
        throw LeoFileAccessError.unavailable(reason: "This file connection doesn’t support downloading files")
    }

    public func publishExclusive(_ destination: String, with source: String) async throws {
        throw LeoFileAccessError.unavailable(reason: "This file connection doesn’t support exclusive publication")
    }

    public func makeDirectory(_ path: String, permissions: UInt16?) async throws {
        throw LeoFileAccessError.unavailable(reason: "This file connection doesn’t support creating folders")
    }
}

/// `LeoFileAccess` over any `LeoFileAccessBackend`: the single place the
/// contract's semantics are implemented.
public struct LeoFileAccessor<Backend: LeoFileAccessBackend>: LeoFileAccess {
    public let backend: Backend
    /// Set by `close()`, after which every call fails as `.closed` -- for
    /// every backend alike.
    private let closed = LeoFileAccessClosedFlag()

    public init(backend: Backend) {
        self.backend = backend
    }

    public func list(_ path: String) async throws -> [LeoFileEntry] {
        try closed.check()
        try Self.validate(path)
        guard try await backend.stat(path).kind == .directory else { throw LeoFileAccessError.notADirectory(path: path) }
        return try await backend.entries(of: path)
            .filter { $0.name != "." && $0.name != ".." }
            .sorted { $0.name < $1.name }
    }

    /// The backend's budget leaves room for `.` and `..`, which are dropped before trimming.
    public func list(_ path: String, within budget: LeoListingBudget) async throws -> LeoBoundedListing {
        try closed.check()
        try Self.validate(path)
        guard try await backend.stat(path).kind == .directory else { throw LeoFileAccessError.notADirectory(path: path) }
        let read = try await backend.entries(
            of: path, within: LeoListingBudget(entries: budget.entries + 2, nameBytes: budget.nameBytes + 3))
        let trimmed = budget.apply(to: read.entries.lazy.filter { $0.name != "." && $0.name != ".." })
        return LeoBoundedListing(
            entries: trimmed.entries.sorted { $0.name < $1.name }, isTruncated: read.isTruncated || trimmed.isTruncated)
    }

    public func stat(_ path: String) async throws -> LeoFileStat {
        try closed.check()
        try Self.validate(path)
        return try await backend.stat(path)
    }

    public func realpath(_ path: String) async throws -> String {
        try closed.check()
        try Self.validate(path)
        let resolved = try await backend.realpath(path)
        guard resolved.hasPrefix("/"), !resolved.contains("\0") else {
            throw LeoFileAccessError.protocolError("the resolved path isn’t an absolute path")
        }
        return resolved
    }

    /// A server's answer is untrusted: anything but an absolute path is a
    /// protocol error rather than a base for relative paths.
    public func homeDirectory() async throws -> String {
        try closed.check()
        let home = try await backend.homeDirectory()
        guard home.hasPrefix("/"), !home.contains("\0") else {
            throw LeoFileAccessError.protocolError("the home directory isn’t an absolute path")
        }
        return home
    }

    public func read(_ path: String, maxBytes: UInt64) async throws -> LeoFileContents {
        try closed.check()
        try Self.validate(path)
        let stat = try await backend.stat(path)
        try Self.requireRegularFile(stat, path: path)
        guard stat.size <= maxBytes else { throw LeoFileAccessError.tooLarge(path: path, size: stat.size, limit: maxBytes) }
        let data = try await backend.contents(of: path, limit: maxBytes)
        guard UInt64(data.count) <= maxBytes else {
            throw LeoFileAccessError.tooLarge(path: path, size: UInt64(data.count), limit: maxBytes)
        }
        return LeoFileContents(data: data, stat: stat)
    }

    /// The `stat` comes first: a folder, FIFO or device never reaches the
    /// backend's open. Once `close()` is called, the next push fails as
    /// `.closed` for every backend alike.
    @discardableResult
    public func read(_ path: String, into sink: any LeoFileByteSink) async throws -> LeoFileStat {
        try closed.check()
        try Self.validate(path)
        let stat = try await backend.stat(path)
        try Self.requireRegularFile(stat, path: path)
        try await backend.stream(path, into: LeoClosableSink(base: sink, closed: closed))
        return stat
    }

    /// Checks the version twice: up front, so a stale save fails before any
    /// bytes move, and again after the temp file is written, just before the
    /// rename, to shrink the race window to the rename itself (an unavoidable
    /// TOCTOU gap -- neither rename(2) nor SFTP offers compare-and-swap).
    /// The returned stat is the temp file's, taken before the rename (which
    /// keeps size and mtime), so a completed save is never reported failed.
    @discardableResult
    public func write(_ data: Data, to path: String, expecting expected: LeoFileVersion?) async throws -> LeoFileStat {
        try closed.check()
        try Self.validate(path)
        let target = try await writeTarget(for: path)
        let existing = try await statIfPresent(target)
        if let existing { try Self.requireRegularFile(existing, path: path) }
        try Self.check(expected, against: existing, path: path)

        let temporary = Self.temporarySibling(of: target)
        do {
            try await backend.create(temporary, from: data, permissions: existing?.permissions)
        } catch {
            throw LeoFileAccessError.wrapping(error, path: temporary).retargeted(to: path)
        }
        let written: LeoFileStat
        do {
            written = try await backend.stat(temporary)
            try Self.check(expected, against: try await statIfPresent(target), path: path)
        } catch {
            try? await backend.remove(temporary)
            throw LeoFileAccessError.wrapping(error, path: temporary).retargeted(to: path)
        }
        do {
            try await backend.replace(target, with: temporary)
        } catch {
            throw LeoFileAccessError.wrapping(error, path: target).retargeted(to: path)
        }
        return written
    }

    /// A complete hidden sibling is atomically published with no-replace
    /// semantics. The destination therefore never contains partial bytes,
    /// including when an SFTP connection disappears during a chunked write.
    /// Failure cleanup never names the destination: an attacker replacing a
    /// path after publication cannot have that replacement unlinked here.
    @discardableResult
    public func create(at path: String, from source: any LeoFileByteSource) async throws -> LeoFileStat {
        try await create(at: path, from: source, staging: Self.temporarySibling(of: path))
    }

    /// `staging` must be a staging-named sibling of `path`
    /// (`LeoFileName.stagingPath(for:)`); anything else is `.invalidPath`.
    @discardableResult
    public func create(at path: String, from source: any LeoFileByteSource, staging staged: String) async throws -> LeoFileStat {
        try closed.check()
        try Self.validate(path)
        try Self.validateStaging(staged, besides: path)
        if try await statIfPresent(path, followingLinks: false) != nil {
            throw LeoFileAccessError.conflict(path: path)
        }
        do {
            // D-355: staging bytes stay private until exclusive publication.
            try await backend.create(staged, from: source, permissions: 0o600)
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw LeoFileAccessError.wrapping(error, path: staged).retargeted(to: path)
        }
        let result: LeoFileStat
        do {
            result = try await backend.stat(staged)
            try Self.requireRegularFile(result, path: path)
        } catch {
            if !Self.isUncertain(error) { try? await backend.remove(staged) }
            throw LeoFileAccessError.wrapping(error, path: staged).retargeted(to: path)
        }
        do {
            try Task.checkCancellation()
            try await backend.publishExclusive(path, with: staged)
        } catch is CancellationError {
            try? await backend.remove(staged)
            throw CancellationError()
        } catch {
            if Self.isUncertain(error) {
                // The RENAME request may have committed before its reply was
                // lost. Never retry or remove either pathname blindly.
                throw LeoFileAccessError.indeterminate(path: path)
            }
            try? await backend.remove(staged)
            if (try? await backend.lstat(path)) != nil { throw LeoFileAccessError.conflict(path: path) }
            throw LeoFileAccessError.wrapping(error, path: path)
        }
        return result
    }

    /// The `lstat` comes first, so a symlink is never followed or unlinked and a folder never
    /// reaches the backend's unlink (SFTP REMOVE on a directory is server-defined).
    public func remove(_ path: String) async throws {
        try closed.check()
        try Self.validate(path)
        let stat = try await backend.lstat(path)
        try Self.requireRegularFile(stat, path: path)
        do {
            try await backend.remove(path)
        } catch {
            throw LeoFileAccessError.wrapping(error, path: path)
        }
    }

    /// A staging file that is already gone (published, or never created)
    /// is fine. Any other path is refused before the backend sees it.
    public func removeStaging(_ path: String) async throws {
        try closed.check()
        try Self.validate(path)
        guard LeoFileName.isStagingName((path as NSString).lastPathComponent) else { throw LeoFileAccessError.invalidPath(path) }
        do {
            try await backend.remove(path)
        } catch LeoFileAccessError.notFound {
            return
        } catch {
            throw LeoFileAccessError.wrapping(error, path: path)
        }
    }

    /// Walks the path's components, creating each missing one private to the
    /// user. Symlinks to directories count as present (`~/.cache` often is
    /// one); `.`/`..` are refused so a path can't climb out of what was named.
    public func ensureDirectory(_ path: String) async throws {
        try closed.check()
        try Self.validate(path)
        let components = path.split(separator: "/", omittingEmptySubsequences: true)
        guard !components.contains(".."), !components.contains(".") else { throw LeoFileAccessError.invalidPath(path) }
        var current = ""
        for component in components {
            current += "/" + component
            try await ensureSingleDirectory(current)
        }
    }

    private func ensureSingleDirectory(_ path: String) async throws {
        if let existing = try await statIfPresent(path) {
            guard existing.kind == .directory else { throw LeoFileAccessError.notADirectory(path: path) }
            return
        }
        do {
            try await backend.makeDirectory(path, permissions: 0o700)
        } catch {
            // Lost a race to another writer: fine as long as it's a directory now.
            if let existing = try? await statIfPresent(path), existing.kind == .directory { return }
            throw LeoFileAccessError.wrapping(error, path: path)
        }
    }

    public func close() async {
        closed.set()
        await backend.close()
    }

    // MARK: - Helpers

    /// A symlink is written through (its target is replaced, the link kept)
    /// -- agent workspaces routinely symlink e.g. `CLAUDE.md` -> `AGENTS.md`.
    /// A dangling link is `.notFound` rather than silently creating its target.
    private func writeTarget(for path: String) async throws -> String {
        guard let link = try await statIfPresent(path, followingLinks: false), link.kind == .symlink else { return path }
        do {
            _ = try await backend.stat(path)
            return try await backend.realpath(path)
        } catch let error as LeoFileAccessError {
            throw error.retargeted(to: path)
        }
    }

    private func statIfPresent(_ path: String, followingLinks: Bool = true) async throws -> LeoFileStat? {
        do {
            return followingLinks ? try await backend.stat(path) : try await backend.lstat(path)
        } catch LeoFileAccessError.notFound {
            return nil
        }
    }

    /// Directories get their own error; FIFOs, sockets and devices are
    /// never opened (a FIFO blocks the opener until a writer appears).
    private static func requireRegularFile(_ stat: LeoFileStat, path: String) throws {
        switch stat.kind {
        case .file: return
        case .directory: throw LeoFileAccessError.isADirectory(path: path)
        case .symlink, .other: throw LeoFileAccessError.failed(path: path, reason: "it isn’t a regular file")
        }
    }

    private static func check(_ expected: LeoFileVersion?, against current: LeoFileStat?, path: String) throws {
        guard let expected, current?.version != expected else { return }
        throw LeoFileAccessError.conflict(path: path)
    }

    private static func validate(_ path: String) throws {
        guard path.hasPrefix("/"), !path.contains("\0") else { throw LeoFileAccessError.invalidPath(path) }
    }

    private static func validateStaging(_ staging: String, besides path: String) throws {
        try validate(staging)
        guard LeoFileName.isStagingName((staging as NSString).lastPathComponent),
              (staging as NSString).deletingLastPathComponent == (path as NSString).deletingLastPathComponent
        else { throw LeoFileAccessError.invalidPath(staging) }
    }

    private static func isUncertain(_ error: Error) -> Bool {
        switch error as? LeoFileAccessError {
        case .disconnected, .closed: true
        default: false
        }
    }

    /// `LeoFileName.stagingPath(for:)`: a hidden sibling of the target.
    public static func temporarySibling(of path: String) -> String {
        LeoFileName.stagingPath(for: path)
    }
}

extension LeoFileAccessor where Backend == LeoLocalFileBackend {
    public static func local() -> LeoFileAccessor<LeoLocalFileBackend> {
        LeoFileAccessor(backend: LeoLocalFileBackend())
    }
}

/// Stops a streaming read at its next push once the accessor is closed.
private struct LeoClosableSink: LeoFileByteSink {
    let base: any LeoFileByteSink
    let closed: LeoFileAccessClosedFlag

    func write(_ data: Data, at offset: UInt64) async throws {
        try closed.check()
        try await base.write(data, at: offset)
    }
}

/// Whether a `LeoFileAccessor` (a value type, copied freely) was closed.
final class LeoFileAccessClosedFlag: @unchecked Sendable {
    private let lock = NSLock()
    private var isSet = false

    func set() {
        lock.withLock { isSet = true }
    }

    func check() throws {
        if lock.withLock({ isSet }) { throw LeoFileAccessError.closed }
    }
}
