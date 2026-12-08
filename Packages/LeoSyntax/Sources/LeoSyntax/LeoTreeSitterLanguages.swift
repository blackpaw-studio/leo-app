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
        grammars.value(for: CacheKey(language: language, isTSX: fileExtension?.lowercased() == "tsx"))
    }

    /// Whether `configuration(for:fileExtension:)` returns at once (the grammar
    /// was compiled already, or found missing), without compiling anything;
    /// for Markdown that includes its inline half.
    public static func isLoaded(_ language: LeoSyntaxLanguage, fileExtension: String?) -> Bool {
        let key = CacheKey(language: language, isTSX: fileExtension?.lowercased() == "tsx")
        return grammars.isLoaded(key) && (language != .markdown || markdownInlineCache.isLoaded(true))
    }

    // Compiling a grammar's queries is the slow part of opening a file (about
    // a second for Swift), so each grammar is loaded once per process.
    private struct CacheKey: Hashable {
        let language: LeoSyntaxLanguage
        let isTSX: Bool
    }

    private static let grammars = LeoLoadCache<CacheKey, LanguageConfiguration> { key in
        withFoldsQuery(withOutlineQuery(load(key.language, fileExtension: key.isTSX ? "tsx" : nil), for: key.language), for: key.language)
    }

    /// Puts one compiled fold query under `.custom("folds")`: the grammar's own where it ships one
    /// (Swift, Zig), else Leo's (`LeoFoldQueries`). Where none compiles there is no entry, so the
    /// document has no folds and its highlighting is untouched.
    private static func withFoldsQuery(_ configuration: LanguageConfiguration?, for language: LeoSyntaxLanguage) -> LanguageConfiguration? {
        guard let configuration else { return nil }
        var queries = configuration.queries
        queries[.custom("folds")] = queries[.custom("folds")]
            ?? compileFoldsQuery((language == .python ? [LeoFoldQueries.python] : []) + LeoFoldQueries.brackets, language: configuration.language)
        return LanguageConfiguration(configuration.language, name: configuration.name, queries: queries)
    }

    /// One query from every source that compiles for `language` (a bracket pattern names tokens
    /// some grammars don't have); nil when none does.
    static func compileFoldsQuery(_ sources: [String], language: Language) -> Query? {
        let valid = sources.filter { (try? Query(language: language, data: Data($0.utf8))) != nil }
        guard !valid.isEmpty else { return nil }
        return try? Query(language: language, data: Data(valid.joined(separator: "\n").utf8))
    }

    /// Swaps in Leo's outline query where the grammar's own tags query is missing or too coarse
    /// (`LeoOutlineQueries`). A query that fails to compile leaves the grammar's own in place.
    private static func withOutlineQuery(_ configuration: LanguageConfiguration?, for language: LeoSyntaxLanguage) -> LanguageConfiguration? {
        guard let configuration, let source = outlineSource(for: language),
              let tags = try? Query(language: configuration.language, data: Data(source.utf8)) else { return configuration }
        var queries = configuration.queries
        queries[.custom("tags")] = tags
        return LanguageConfiguration(configuration.language, name: configuration.name, queries: queries)
    }

    private static func outlineSource(for language: LeoSyntaxLanguage) -> String? {
        switch language {
        case .swift: LeoOutlineQueries.swift
        case .zig: LeoOutlineQueries.zig
        case .go: LeoOutlineQueries.go
        case .typescript:
            queriesURL(inBundleNamed: "LeoSyntax_TreeSitterJavaScript")
                .flatMap { try? String(contentsOf: $0.appendingPathComponent("tags.scm"), encoding: .utf8) }
                .map { $0 + "\n" + LeoOutlineQueries.typeScriptAdditions }
        default: nil
        }
    }

    private static func load(_ language: LeoSyntaxLanguage, fileExtension: String?) -> LanguageConfiguration? {
        switch language {
        case .swift: load(tree_sitter_swift(), "Swift", "TreeSitterSwift_TreeSitterSwift")
        case .zig: load(tree_sitter_zig(), "Zig", "TreeSitterZig_TreeSitterZig")
        case .go: load(tree_sitter_go(), "Go", "TreeSitterGo_TreeSitterGo")
        case .python: load(tree_sitter_python(), "Python", "LeoSyntax_TreeSitterPython")
        case .javascript: load(tree_sitter_javascript(), "JavaScript", "LeoSyntax_TreeSitterJavaScript")
        case .typescript: loadTypeScript(isTSX: fileExtension?.lowercased() == "tsx")
        case .json: load(tree_sitter_json(), "JSON", "TreeSitterJSON_TreeSitterJSON")
        case .markdown: load(tree_sitter_markdown(), "Markdown", "TreeSitterMarkdown_TreeSitterMarkdown")
        case .shell: load(tree_sitter_bash(), "Bash", "TreeSitterBash_TreeSitterBash")
        case .yaml: load(tree_sitter_yaml(), "YAML", "LeoSyntax_TreeSitterYAML")
        case .toml: load(tree_sitter_toml(), "TOML", "TreeSitterTOML_TreeSitterTOML")
        case .c: load(tree_sitter_c(), "C", "TreeSitterC_TreeSitterC")
        }
    }

    /// tree-sitter-typescript's highlights.scm only adds the TypeScript-specific
    /// nodes: the JavaScript queries (plus the JSX ones for TSX) have to come
    /// with it, in front so the TypeScript patterns win (the order upstream's
    /// own highlight list is meant to produce).
    private static func loadTypeScript(isTSX: Bool) -> LanguageConfiguration? {
        let bundleName = isTSX ? "TreeSitterTypeScript_TreeSitterTSX" : "TreeSitterTypeScript_TreeSitterTypeScript"
        let base = isTSX
            ? load(tree_sitter_tsx(), "TSX", bundleName)
            : load(tree_sitter_typescript(), "TypeScript", bundleName)
        guard let base, let typeScript = queriesURL(inBundleNamed: bundleName),
              let javaScript = queriesURL(inBundleNamed: "LeoSyntax_TreeSitterJavaScript") else { return nil }
        let sources = ["highlights.scm"].map { javaScript.appendingPathComponent($0) }
            + (isTSX ? [javaScript.appendingPathComponent("highlights-jsx.scm")] : [])
            + [typeScript.appendingPathComponent("highlights.scm")]
        do {
            let combined = try sources.map { try Data(contentsOf: $0) }.joined(separator: Data("\n".utf8))
            var queries = base.queries
            queries[.highlights] = try Query(language: base.language, data: Data(combined))
            return LanguageConfiguration(base.language, name: base.name, queries: queries)
        } catch {
            return nil
        }
    }

    /// The inline half of Markdown, injected into the block grammar's `inline` nodes.
    public static func markdownInlineConfiguration() -> LanguageConfiguration? {
        markdownInlineCache.value(for: true)
    }

    private static let markdownInlineCache = LeoLoadCache<Bool, LanguageConfiguration> { _ in
        load(tree_sitter_markdown_inline(), "MarkdownInline", "TreeSitterMarkdown_TreeSitterMarkdownInline")
    }

    /// Compiles what opening a `language` document needs (Markdown's inline
    /// half too), so a later open finds it cached. Meant for a background thread.
    public static func warm(_ language: LeoSyntaxLanguage, fileExtension: String?) {
        _ = configuration(for: language, fileExtension: fileExtension)
        if language == .markdown { _ = markdownInlineConfiguration() }
    }

    private static func load(_ pointer: OpaquePointer?, _ name: String, _ bundleName: String) -> LanguageConfiguration? {
        guard let pointer, let queriesURL = queriesURL(inBundleNamed: bundleName) else { return nil }
        return try? LanguageConfiguration(pointer, name: name, queriesURL: queriesURL)
    }

    /// Finds `<bundleName>.bundle`'s `queries` directory. The app embeds the
    /// bundles in its Resources; under `swift test` they sit beside the
    /// `.xctest` product, which SwiftTreeSitter's own lookup doesn't search.
    /// Nil when it isn't found. (`Bundle.module` is left out of the search: it
    /// `fatalError`s when LeoSyntax's own resource bundle is missing, and a
    /// missing grammar bundle should only mean no highlighting. The bundle
    /// holding this code stands in for it: under `swift test` that is the
    /// `.xctest` product, beside the resource bundles.)
    static func queriesURL(inBundleNamed bundleName: String) -> URL? {
        let searchDirectories = ([Bundle.main, Bundle(for: BundleLocator.self)] + Bundle.allBundles + Bundle.allFrameworks)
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

/// Anchors `Bundle(for:)` to the bundle this module's code lives in.
private final class BundleLocator {}
