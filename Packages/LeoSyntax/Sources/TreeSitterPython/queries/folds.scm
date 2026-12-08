; Leo-authored (not upstream): tree-sitter-python ships no folds query, and a
; Python block has no closing bracket to fold on. Each node runs from its
; header line through the last line of its body.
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
] @fold
