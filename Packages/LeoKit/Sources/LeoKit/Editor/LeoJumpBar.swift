import Foundation

public enum LeoJumpBar {
    public struct Segment: Equatable, Sendable {
        public enum Kind: Equatable, Sendable { case folder, file, symbol }
        public let text: String
        public let kind: Kind
    }

    public struct OutlineEntry: Equatable, Sendable {
        public let name: String
        public let kind: String
        public let line: Int

        public init(name: String, kind: String, line: Int) {
            self.name = name
            self.kind = kind
            self.line = line
        }
    }

    public struct OutlineSection: Equatable, Sendable {
        public let title: String
        public let entries: [OutlineEntry]
    }

    /// The jump bar's path: the file's folders and name relative to `workspaceRoot` when it is
    /// inside it, else the host path (a local home folder shown as `~`), then the symbols
    /// around the caret. Names come from a host or terminal output, so each is sanitized.
    public static func segments(
        path: String, host: LeoHostID, workspaceRoot: String?, enclosing: [String], home: String? = nil
    ) -> [Segment] {
        var components = relativeComponents(of: path, under: workspaceRoot)
            ?? hostComponents(of: path, isLocal: host == .local, home: home)
        if components.isEmpty { components = [path] }
        let file = components.count - 1
        let path = components.enumerated().map { index, text in
            Segment(text: LeoSFTPServerText.sanitized(text), kind: index == file ? .file : .folder)
        }
        return path + enclosing.map { Segment(text: LeoSFTPServerText.sanitized($0), kind: .symbol) }
    }

    private static func relativeComponents(of path: String, under root: String?) -> [String]? {
        guard var root, !root.isEmpty else { return nil }
        while root.count > 1, root.hasSuffix("/") { root.removeLast() }
        let prefix = root == "/" ? "/" : root + "/"
        guard path.hasPrefix(prefix), path.count > prefix.count else { return nil }
        return path.dropFirst(prefix.count).split(separator: "/").map(String.init)
    }

    private static func hostComponents(of path: String, isLocal: Bool, home: String?) -> [String] {
        if isLocal, let home, !home.isEmpty, home != "/", path.hasPrefix(home + "/") {
            return ["~"] + path.dropFirst(home.count + 1).split(separator: "/").map(String.init)
        }
        return path.split(separator: "/").map(String.init)
    }

    /// The outline popover's sections: `LeoSymbolKind`'s groups in its fixed order, then any other
    /// kind by name, each keeping source order.
    public static func outline(_ entries: [OutlineEntry]) -> [OutlineSection] {
        let titled = entries.map { (title: LeoSymbolKind.from(captureKind: $0.kind).groupTitle, entry: $0) }
        let known = LeoSymbolKind.groupOrder
        let others = Set(titled.map(\.title)).subtracting(known).sorted()
        return (known + others).compactMap { title -> OutlineSection? in
            let matching = titled.filter { $0.title == title }.map(\.entry)
            return matching.isEmpty ? nil : OutlineSection(title: title, entries: matching)
        }
    }
}
