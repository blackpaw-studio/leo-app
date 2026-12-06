import Foundation
import SwiftTreeSitter
import TreeSitterBash
import TreeSitterC
import TreeSitterGo
import TreeSitterJSON
import TreeSitterJavaScript
import TreeSitterMarkdown
import TreeSitterMarkdownInline
import TreeSitterPython
import TreeSitterSwift
import TreeSitterTOML
import TreeSitterTSX
import TreeSitterTypeScript
import TreeSitterYAML
import TreeSitterZig

/// The languages that have a tree-sitter grammar bundled with Leo.
public enum LeoSyntaxLanguage: String, CaseIterable, Sendable {
    case swift, zig, go, python, javascript, typescript, json, markdown, shell, yaml, toml, c
}

/// Builds tree-sitter `LanguageConfiguration`s (parser plus highlights query)
/// for the bundled grammars. Each grammar package ships its queries in an SPM
/// resource bundle named `<Package>_<Target>`.
public enum LeoTreeSitterLanguages {
    /// Returns nil when the grammar or its query bundle can't be loaded, so
    /// callers can fall back to the regex highlighter. `fileExtension` picks
    /// TSX over TypeScript.
    public static func configuration(
        for language: LeoSyntaxLanguage,
        fileExtension: String?
    ) -> LanguageConfiguration? {
        switch language {
        case .swift: load(tree_sitter_swift(), "Swift", "TreeSitterSwift_TreeSitterSwift")
        case .zig: load(tree_sitter_zig(), "Zig", "TreeSitterZig_TreeSitterZig")
        case .go: load(tree_sitter_go(), "Go", "TreeSitterGo_TreeSitterGo")
        case .python: load(tree_sitter_python(), "Python", "TreeSitterPython_TreeSitterPython")
        case .javascript: load(tree_sitter_javascript(), "JavaScript", "TreeSitterJavaScript_TreeSitterJavaScript")
        case .typescript:
            if fileExtension?.lowercased() == "tsx" {
                load(tree_sitter_tsx(), "TSX", "TreeSitterTypeScript_TreeSitterTSX")
            } else {
                load(tree_sitter_typescript(), "TypeScript", "TreeSitterTypeScript_TreeSitterTypeScript")
            }
        case .json: load(tree_sitter_json(), "JSON", "TreeSitterJSON_TreeSitterJSON")
        case .markdown: load(tree_sitter_markdown(), "Markdown", "TreeSitterMarkdown_TreeSitterMarkdown")
        case .shell: load(tree_sitter_bash(), "Bash", "TreeSitterBash_TreeSitterBash")
        case .yaml: load(tree_sitter_yaml(), "YAML", "TreeSitterYAML_TreeSitterYAML")
        case .toml: load(tree_sitter_toml(), "TOML", "TreeSitterTOML_TreeSitterTOML")
        case .c: load(tree_sitter_c(), "C", "TreeSitterC_TreeSitterC")
        }
    }

    /// The inline half of Markdown, injected into the block grammar's `inline` nodes.
    public static func markdownInlineConfiguration() -> LanguageConfiguration? {
        load(tree_sitter_markdown_inline(), "MarkdownInline", "TreeSitterMarkdown_TreeSitterMarkdownInline")
    }

    private static func load(_ pointer: OpaquePointer?, _ name: String, _ bundleName: String) -> LanguageConfiguration? {
        guard let pointer, let queriesURL = queriesURL(inBundleNamed: bundleName) else { return nil }
        return try? LanguageConfiguration(pointer, name: name, queriesURL: queriesURL)
    }

    /// Finds `<bundleName>.bundle`'s `queries` directory. The app embeds the
    /// bundles in its Resources; under `swift test` they sit beside the
    /// `.xctest` product, which SwiftTreeSitter's own lookup doesn't search.
    static func queriesURL(inBundleNamed bundleName: String) -> URL? {
        let searchDirectories = ([Bundle.main, Bundle.module] + Bundle.allBundles + Bundle.allFrameworks)
            .flatMap { [$0.resourceURL, $0.bundleURL.deletingLastPathComponent()] }
            .compactMap { $0 }
        let layouts = ["queries", "Contents/Resources/queries"]
        for directory in searchDirectories {
            let bundle = directory.appendingPathComponent("\(bundleName).bundle", isDirectory: true)
            for layout in layouts {
                let candidate = bundle.appendingPathComponent(layout, isDirectory: true)
                if FileManager.default.fileExists(atPath: candidate.path) { return candidate }
            }
        }
        return nil
    }
}
