/// The colour classes the editor's theme distinguishes, shared by the regex
/// highlighter and the tree-sitter capture map.
public enum LeoSyntaxToken: String, CaseIterable, Sendable {
    case keyword, type, string, comment, number, literal, attribute, variable, key, heading, code, emphasis, link
}
