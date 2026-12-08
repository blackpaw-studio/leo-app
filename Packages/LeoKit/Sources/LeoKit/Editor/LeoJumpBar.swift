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
        /// 0-based.
        public let line: Int
        /// The name of the innermost declaration around this one that holds members: a type, or the
        /// function a nested function sits in.
        public let container: String?
        /// The capture kind of that declaration (`class`, `function`, ...).
        public let containerKind: String?
        /// The declaration's first line, trimmed.
        public let signature: String
        /// Where `name` sits in `signature` (UTF-16), when the signature's line holds it.
        public let nameInSignature: NSRange?

        public init(
            name: String, kind: String, line: Int, container: String? = nil, containerKind: String? = nil,
            signature: String = "", nameInSignature: NSRange? = nil
        ) {
            self.name = name
            self.kind = kind
            self.line = line
            self.container = container
            self.containerKind = containerKind
            self.signature = signature
            self.nameInSignature = nameInSignature
        }

        /// The kind the badge and group show: a function inside a type is a method.
        public var symbolKind: LeoSymbolKind { .from(captureKind: kind, containerKind: containerKind) }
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
        let titled = entries.map { (title: $0.symbolKind.groupTitle, entry: $0) }
        return LeoSymbolKind.orderedGroupTitles(of: Set(titled.map(\.title))).map { title in
            OutlineSection(title: title, entries: titled.filter { $0.title == title }.map(\.entry))
        }
    }
}
