import Foundation

/// Fold queries Leo builds itself. They are compiled in code, one optional query per language
/// configuration (`LeoTreeSitterLanguages.withFoldsQuery`), never shipped as a `.scm` file in a
/// grammar bundle: SwiftTreeSitter throws on any bad file in a bundle's `queries` directory, and
/// that would take the grammar's highlighting down with it.
///
/// A capture named `fold` is a brace or bracket block. `fold.indent` is an indentation block
/// (Python), whose last line is body text rather than a closing delimiter.
enum LeoFoldQueries {
    /// tree-sitter-python ships no folds query. Each node runs from its header line through the
    /// last line of its body.
    static let python = """
    [
      (function_definition)
      (class_definition)
      (if_statement)
      (elif_clause)
      (else_clause)
      (for_statement)
      (while_statement)
      (try_statement)
      (except_clause)
      (finally_clause)
      (with_statement)
      (match_statement)
      (case_clause)
    ] @fold.indent
    """

    static let bracketPairs = [("{", "}"), ("[", "]"), ("(", ")")]

    /// A named node whose first and last children are a matching bracket pair. The `.` anchors
    /// keep a node that merely contains a bracket (a Go `switch x {`) from matching.
    static func bracketPattern(_ open: String, _ close: String) -> String {
        "(_ . \"\(open)\" \"\(close)\" .) @fold"
    }

    static let brackets = bracketPairs.map(bracketPattern)
}
