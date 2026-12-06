// swift-tools-version: 6.2
import PackageDescription

// Matches the Leo macOS app target's Swift settings (Swift 5 language mode,
// Approachable Concurrency, MemberImportVisibility), like LeoKit's package.
let swiftSettings: [SwiftSetting] = [
    .swiftLanguageMode(.v5),
    .enableUpcomingFeature("DisableOutwardActorInference"),
    .enableUpcomingFeature("GlobalActorIsolatedTypesUsability"),
    .enableUpcomingFeature("InferIsolatedConformances"),
    .enableUpcomingFeature("InferSendableFromCaptures"),
    .enableUpcomingFeature("NonisolatedNonsendingByDefault"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

// Every dependency is pinned (Package.resolved holds the exact revisions);
// licences are recorded in ACKNOWLEDGEMENTS.md (MIT / BSD-3-Clause only).
//
// Quirks of the upstream packages:
// - Neon `main` requires SwiftTreeSitter `branch: main`, which can't be
//   combined with an exact 0.10.0 pin (two requirements, one identity).
// - The python, javascript and yaml grammar manifests decide whether to
//   compile `src/scanner.c` with `fileExists(atPath: "src/scanner.c")`,
//   which is relative to the manifest *evaluator's* working directory, not
//   the grammar's. Under Xcode that drops the scanners and linking fails, so
//   those three are vendored below (see Sources/VENDORED.md).
let package = Package(
    name: "LeoSyntax",
    platforms: [.macOS(.v13)],
    products: [
        .library(name: "LeoSyntax", targets: ["LeoSyntax"]),
    ],
    dependencies: [
        .package(url: "https://github.com/ChimeHQ/SwiftTreeSitter", branch: "main"),
        .package(url: "https://github.com/ChimeHQ/Neon", revision: "38cf4a6a05a6aa1e038b65a16f773c77d4145efc"),
        .package(url: "https://github.com/alex-pinkus/tree-sitter-swift", exact: "0.7.4-with-generated-files"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-go", exact: "0.25.0"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-typescript", exact: "0.23.2"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-json", exact: "0.24.8"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-bash", exact: "0.25.1"),
        .package(url: "https://github.com/tree-sitter/tree-sitter-c", exact: "0.24.2"),
        .package(url: "https://github.com/tree-sitter-grammars/tree-sitter-toml", exact: "0.7.0"),
        .package(url: "https://github.com/tree-sitter-grammars/tree-sitter-markdown", exact: "0.5.4"),
        .package(url: "https://github.com/tree-sitter-grammars/tree-sitter-zig", exact: "1.1.2"),
    ],
    targets: [
        .target(
            name: "TreeSitterPython",
            path: "Sources/TreeSitterPython",
            exclude: ["LICENSE"],
            sources: ["src/parser.c", "src/scanner.c"],
            resources: [.copy("queries")],
            publicHeadersPath: "include",
            cSettings: [.headerSearchPath("src")]
        ),
        .target(
            name: "TreeSitterJavaScript",
            path: "Sources/TreeSitterJavaScript",
            exclude: ["LICENSE"],
            sources: ["src/parser.c", "src/scanner.c"],
            resources: [.copy("queries")],
            publicHeadersPath: "include",
            cSettings: [.headerSearchPath("src")]
        ),
        .target(
            name: "TreeSitterYAML",
            path: "Sources/TreeSitterYAML",
            exclude: ["LICENSE"],
            sources: ["src/parser.c", "src/scanner.c", "src/schema.core.c", "src/schema.json.c", "src/schema.legacy.c"],
            resources: [.copy("queries")],
            publicHeadersPath: "include",
            cSettings: [.headerSearchPath("src")]
        ),
        .target(
            name: "LeoSyntax",
            dependencies: [
                .product(name: "SwiftTreeSitter", package: "SwiftTreeSitter"),
                .product(name: "SwiftTreeSitterLayer", package: "SwiftTreeSitter"),
                .product(name: "Neon", package: "Neon"),
                .product(name: "TreeSitterSwift", package: "tree-sitter-swift"),
                .product(name: "TreeSitterGo", package: "tree-sitter-go"),
                "TreeSitterPython",
                "TreeSitterJavaScript",
                .product(name: "TreeSitterTypeScript", package: "tree-sitter-typescript"),
                .product(name: "TreeSitterJSON", package: "tree-sitter-json"),
                .product(name: "TreeSitterBash", package: "tree-sitter-bash"),
                .product(name: "TreeSitterC", package: "tree-sitter-c"),
                "TreeSitterYAML",
                .product(name: "TreeSitterTOML", package: "tree-sitter-toml"),
                .product(name: "TreeSitterMarkdown", package: "tree-sitter-markdown"),
                .product(name: "TreeSitterZig", package: "tree-sitter-zig"),
            ],
            resources: [.copy("Resources/ACKNOWLEDGEMENTS.md")],
            swiftSettings: swiftSettings
        ),
        .testTarget(
            name: "LeoSyntaxTests",
            dependencies: ["LeoSyntax"],
            swiftSettings: swiftSettings
        ),
    ]
)
