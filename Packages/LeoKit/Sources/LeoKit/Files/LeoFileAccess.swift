import Foundation

extension LeoFileAccess {
    /// An access that can't resolve links answers with the path it was given.
    public func realpath(_ path: String) async throws -> String { path }
}

/// Reads and writes files on the selected host: the local filesystem for
/// localhost, SFTP over the app's SSH ControlMaster for a remote host. Both
/// backends share `LeoFileAccessor`'s semantics, so callers (the editor pane,
/// the workspace browser) see identical behaviour and identical errors either
/// way. Every path must be absolute; every error is a `LeoFileAccessError`.
public protocol LeoFileAccess: Sendable {
    /// The directory's entries (never `.`/`..`), sorted by name. Entries are
    /// described without following symlinks; `path` itself may be a symlink
    /// to a directory.
    func list(_ path: String) async throws -> [LeoFileEntry]

    /// `list`, stopping once the directory holds more than `budget`: a huge or endless directory
    /// is never read whole. The kept entries are the first the host returned, then sorted.
    func list(_ path: String, within budget: LeoListingBudget) async throws -> LeoBoundedListing

    /// Follows symlinks.
    func stat(_ path: String) async throws -> LeoFileStat

    /// `path`, which exists, with every symlink resolved.
    func realpath(_ path: String) async throws -> String

    /// The host user's home directory (what `~` means in a surfaced path).
    func homeDirectory() async throws -> String

    /// The file's bytes plus the `stat` taken *before* reading, so
    /// `contents.stat.version` is safe to pass back to `write` as the
    /// conflict token (a change racing the read makes a save report a
    /// conflict rather than silently clobbering it).
    func read(_ path: String, maxBytes: UInt64) async throws -> LeoFileContents

    /// Pushes the regular file's bytes into `sink` in bounded pieces (a
    /// chunk locally, a read window over SFTP) and returns the `stat` taken
    /// *before* reading. Anything but a regular file fails before a byte is
    /// pushed. An error from `sink` ends the read and is rethrown.
    @discardableResult
    func read(_ path: String, into sink: any LeoFileByteSink) async throws -> LeoFileStat

    /// Atomically replaces `path` (temp file in the same directory, then
    /// rename over it), keeping the existing file's permission bits. Writing
    /// through a symlink replaces the link's target, not the link. With a
    /// non-nil `expected`, fails with `.conflict` unless the file still has
    /// exactly that version. Returns the stat of the written file.
    ///
    /// Because the file is replaced rather than rewritten in place, the
    /// saved file is a new inode: saving needs write permission on the
    /// containing directory (a writable file in a read-only directory fails
    /// with `.permissionDenied`), and only the permission bits carry over --
    /// the original's owner and group (it is now owned by whoever saved it),
    /// ACLs, extended attributes and hard links (other links keep the old
    /// contents) are lost.
    @discardableResult
    func write(_ data: Data, to path: String, expecting expected: LeoFileVersion?) async throws -> LeoFileStat

    /// Creates a new regular file from `source`, pulled in bounded chunks,
    /// without ever replacing an existing path. A collision is `.conflict`;
    /// a failed create leaves no destination.
    @discardableResult
    func create(at path: String, from source: any LeoFileByteSource) async throws -> LeoFileStat

    /// `create`, staging the bytes at `staging`, a name from
    /// `LeoFileName.stagingPath(for: path)`, so a caller whose connection is
    /// lost mid-create knows which leftover to remove later
    /// (`removeStaging`). Anything but a staging-named sibling of `path` is
    /// `.invalidPath`.
    @discardableResult
    func create(at path: String, from source: any LeoFileByteSource, staging: String) async throws -> LeoFileStat

    /// Deletes one regular file. Directories and symlinks are refused
    /// (`.isADirectory`, or `.failed` for a link, FIFO or device) and left
    /// untouched, so a caller can never unlink a link instead of its target
    /// or recurse into a folder; a missing path is `.notFound`.
    func remove(_ path: String) async throws

    /// Removes a staging file a create left behind (one whose connection
    /// was lost, so its backend couldn't clean up). Refuses, as
    /// `.invalidPath`, any path whose name `LeoFileName.isStagingName`
    /// rejects; an already-absent staging file is not an error.
    func removeStaging(_ path: String) async throws

    /// `mkdir -p`: makes `path` and any missing parents, each private to the
    /// user (0700). Already-present directories (symlinks to one included)
    /// are left untouched; anything else in the way fails.
    func ensureDirectory(_ path: String) async throws

    /// Releases any connection the accessor holds (the SFTP session) at
    /// once, without waiting for what's in flight, which fails. Final: every
    /// later call fails with `.closed` and nothing reconnects. Safe to call
    /// more than once.
    func close() async
}

extension LeoFileAccess {
    /// Test doubles read the whole listing and trim it.
    public func list(_ path: String, within budget: LeoListingBudget) async throws -> LeoBoundedListing {
        budget.apply(to: try await list(path))
    }

    /// Test doubles and specialized read-only accessors remain source
    /// compatible. Production local and SFTP access use
    /// `LeoFileAccessor`'s exclusive implementation.
    public func create(at path: String, from source: any LeoFileByteSource) async throws -> LeoFileStat {
        throw LeoFileAccessError.unavailable(reason: "This file connection doesn’t support creating files")
    }

    public func create(at path: String, from source: any LeoFileByteSource, staging: String) async throws -> LeoFileStat {
        throw LeoFileAccessError.unavailable(reason: "This file connection doesn’t support creating files")
    }

    public func removeStaging(_ path: String) async throws {
        throw LeoFileAccessError.unavailable(reason: "This file connection doesn’t support removing files")
    }

    public func ensureDirectory(_ path: String) async throws {
        throw LeoFileAccessError.unavailable(reason: "This file connection doesn’t support creating folders")
    }

    public func read(_ path: String, into sink: any LeoFileByteSink) async throws -> LeoFileStat {
        throw LeoFileAccessError.unavailable(reason: "This file connection doesn’t support downloading files")
    }

    @discardableResult
    public func create(_ data: Data, at path: String) async throws -> LeoFileStat {
        try await create(at: path, from: data)
    }
}

public enum LeoFileKind: Equatable, Sendable {
    case file
    case directory
    case symlink
    /// Sockets, FIFOs, devices -- listed, never opened.
    case other

    /// Maps the `S_IFMT` bits of a POSIX `st_mode`.
    public init(mode: UInt32) {
        switch mode & 0o170000 {
        case 0o100000: self = .file
        case 0o040000: self = .directory
        case 0o120000: self = .symlink
        default: self = .other
        }
    }
}

/// Opaque "has this file changed since I read it" token. Equality is exact;
/// each backend fills `modified` at its native precision (nanoseconds
/// locally, whole seconds over SFTP v3), which is why `size` rides along --
/// a same-second rewrite over SFTP is still caught when the length changed.
public struct LeoFileVersion: Hashable, Sendable {
    public let modified: Date
    public let size: UInt64

    public init(modified: Date, size: UInt64) {
        self.modified = modified
        self.size = size
    }
}

public struct LeoFileStat: Equatable, Sendable {
    public let kind: LeoFileKind
    public let size: UInt64
    public let modified: Date
    /// Permission bits only (`mode & 0o7777`).
    public let permissions: UInt16

    public init(kind: LeoFileKind, size: UInt64, modified: Date, permissions: UInt16) {
        self.kind = kind
        self.size = size
        self.modified = modified
        self.permissions = permissions
    }

    public var version: LeoFileVersion { LeoFileVersion(modified: modified, size: size) }
}

public struct LeoFileEntry: Equatable, Sendable {
    public let name: String
    public let kind: LeoFileKind
    public let size: UInt64
    public let modified: Date

    public init(name: String, kind: LeoFileKind, size: UInt64, modified: Date) {
        self.name = name
        self.kind = kind
        self.size = size
        self.modified = modified
    }
}

public struct LeoFileContents: Equatable, Sendable {
    public let data: Data
    public let stat: LeoFileStat

    public init(data: Data, stat: LeoFileStat) {
        self.data = data
        self.stat = stat
    }
}
