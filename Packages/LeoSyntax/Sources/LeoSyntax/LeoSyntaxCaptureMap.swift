/// Maps tree-sitter highlight capture names (`@keyword.control`, `@string`)
/// to the theme's `LeoSyntaxToken`s.
///
/// A dotted name resolves by its longest listed prefix, so `keyword.control.return`
/// is a keyword unless a more specific entry says otherwise. Names the theme
/// has no colour for (functions, operators, punctuation) are deliberately plain.
public enum LeoSyntaxCaptureMap {
    public enum Resolution: Equatable, Sendable {
        case token(LeoSyntaxToken)
        /// Deliberately drawn in the plain text colour.
        case plain
        /// Not in the map: the capture-map test fails on these.
        case unmapped
        /// A hint for another tool (spell checking): says nothing about colour.
        case ignored
    }

    public static func resolve(_ captureName: String) -> Resolution {
        var name = Substring(captureName)
        while true {
            if let resolution = table[String(name)] { return resolution }
            guard let dot = name.lastIndex(of: ".") else { return .unmapped }
            name = name[..<dot]
        }
    }

    private static let table: [String: Resolution] = {
        let tokens: [LeoSyntaxToken: [String]] = [
            .keyword: ["keyword", "include", "repeat", "conditional", "exception", "storageclass", "define", "import"],
            .type: ["type", "constructor"],
            .string: ["string", "character", "escape", "string.regexp"],
            .key: ["string.special.key"],
            .number: ["number"],
            .literal: ["boolean", "constant", "variable.builtin"],
            .comment: ["comment"],
            .attribute: ["attribute"],
            .heading: ["text.title", "markup.heading"],
            .emphasis: ["text.strong", "text.emphasis", "markup.strong", "markup.italic"],
            .code: ["text.literal", "markup.raw"],
            .link: ["text.uri", "text.reference", "markup.link"],
        ]
        let plain = [
            "operator", "punctuation", "delimiter", "function", "method", "variable", "property", "label",
            "module", "namespace", "parameter", "field", "none", "embedded", "cImport",
            // JSX element names (TSX): the theme has no tag colour.
            "tag",
        ]
        var result: [String: Resolution] = [:]
        for (token, names) in tokens {
            for name in names { result[name] = .token(token) }
        }
        for name in plain { result[name] = .plain }
        for name in ["spell", "nospell"] { result[name] = .ignored }
        return result
    }()
}
