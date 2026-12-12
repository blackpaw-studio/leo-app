import Foundation

/// Where the diff pane's file sits in the navigator's order, and what a previous or next step
/// picks. Pure: the picker, the header buttons and the menu all read this and write the selection.
public struct LeoChangedFileNavigation: Sendable, Equatable {
    public let paths: [String]
    /// The shown file's position in `paths`; nil with no current file or one the list doesn't hold.
    public let index: Int?

    public init(paths: [String], current: String?) {
        self.paths = paths
        self.index = current.flatMap { paths.firstIndex(of: $0) }
    }

    public var isEmpty: Bool { paths.isEmpty }

    /// The file before the current one; nil at the first file, and with no current file.
    public var previous: String? {
        guard let index, index > 0 else { return nil }
        return paths[index - 1]
    }

    /// The file after the current one, the first file when there is no current one; nil at the last.
    public var next: String? {
        guard let index else { return paths.first }
        return index + 1 < paths.count ? paths[index + 1] : nil
    }

    /// The files whose path holds every whitespace-separated token of `query`, case-insensitively,
    /// in their original order. A blank query keeps everything.
    public static func filter(_ files: [LeoChangedFile], query: String) -> [LeoChangedFile] {
        let tokens = query.split(whereSeparator: \.isWhitespace).map { $0.lowercased() }
        guard !tokens.isEmpty else { return files }
        return files.filter { file in
            let path = file.path.lowercased()
            return tokens.allSatisfy { path.contains($0) }
        }
    }
}
