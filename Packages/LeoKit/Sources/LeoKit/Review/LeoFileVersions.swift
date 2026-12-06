import Foundation

/// One blob of a file at a revision.
public enum LeoFileBlob: Sendable, Equatable {
    /// The file does not exist at that revision.
    case absent
    case text(String)
    /// It exists but is not valid UTF-8 (binary, or another encoding).
    case undecodable

    public init(_ data: Data?) {
        guard let data else { self = .absent; return }
        let decoded = LeoTextDecoding.decode(data)
        self = decoded.isValidUTF8 ? .text(decoded.text) : .undecodable
    }

    public var text: String? {
        if case .text(let text) = self { return text }
        return nil
    }
}

/// A file's merge-base, HEAD and index versions, each fetched the first time it is asked for
/// and kept after that. A loader that throws is not cached, so the next ask tries again.
public actor LeoFileVersions {
    public typealias Loader = @Sendable () async throws -> Data?

    private let loaders: [Slot: Loader]
    private var cache: [Slot: LeoFileBlob] = [:]

    private enum Slot: Hashable { case mergeBase, head, index }

    public init(mergeBase: @escaping Loader, head: @escaping Loader, index: @escaping Loader) {
        loaders = [.mergeBase: mergeBase, .head: head, .index: index]
    }

    public func mergeBase() async throws -> LeoFileBlob { try await blob(.mergeBase) }
    public func head() async throws -> LeoFileBlob { try await blob(.head) }
    public func index() async throws -> LeoFileBlob { try await blob(.index) }

    private func blob(_ slot: Slot) async throws -> LeoFileBlob {
        if let cached = cache[slot] { return cached }
        let loaded = LeoFileBlob(try await loaders[slot]!())
        cache[slot] = loaded
        return loaded
    }
}
