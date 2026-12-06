# Vendored tree-sitter grammars

Unmodified copies of the generated C sources, headers and queries (MIT; each
directory keeps its LICENSE). Vendored because the upstream `Package.swift`
files probe for `src/scanner.c` relative to the wrong directory and lose the
scanner under Xcode (link error).

| Directory | Upstream | Tag | Commit |
|---|---|---|---|
| TreeSitterPython | tree-sitter/tree-sitter-python | v0.25.0 | 293fdc02038ee2bf0e2e206711b69c90ac0d413f |
| TreeSitterJavaScript | tree-sitter/tree-sitter-javascript | v0.25.0 | 44c892e0be055ac465d5eeddae6d3e194424e7de |
| TreeSitterYAML | tree-sitter-grammars/tree-sitter-yaml | v0.7.2 | 7708026449bed86239b1cd5bce6e3c34dbca6415 |

To update: copy `src/` (minus `grammar.json`, `node-types.json`), `queries/`
and `LICENSE` from the new tag, and the `bindings/swift/.../<name>.h` header
as `include/TreeSitter<Name>.h`.
