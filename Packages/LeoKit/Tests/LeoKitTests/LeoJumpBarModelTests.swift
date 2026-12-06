import Foundation
import Testing

@testable import LeoKit

struct LeoJumpBarModelTests {
    private func texts(_ segments: [LeoJumpBar.Segment]) -> [String] { segments.map(\.text) }

    @Test func breadcrumbsAreRelativeToTheWorkspaceRoot() {
        let segments = LeoJumpBar.segments(
            path: "/work/repo/Sources/App/main.swift", host: .local, workspaceRoot: "/work/repo", enclosing: [])
        #expect(texts(segments) == ["Sources", "App", "main.swift"])
        #expect(segments.map(\.kind) == [.folder, .folder, .file])
    }

    @Test func aTrailingSlashOnTheRootIsIgnored() {
        let segments = LeoJumpBar.segments(path: "/work/repo/a.swift", host: .local, workspaceRoot: "/work/repo/", enclosing: [])
        #expect(texts(segments) == ["a.swift"])
    }

    @Test func aLookalikeRootPrefixIsNotInsideTheRoot() {
        let segments = LeoJumpBar.segments(path: "/work/repo2/a.swift", host: .local, workspaceRoot: "/work/repo", enclosing: [])
        #expect(texts(segments) == ["work", "repo2", "a.swift"])
    }

    @Test func outsideTheRootTheHostPathShowsWithHomeAbbreviated() {
        let segments = LeoJumpBar.segments(
            path: "/Users/me/notes/todo.md", host: .local, workspaceRoot: nil, enclosing: [], home: "/Users/me")
        #expect(texts(segments) == ["~", "notes", "todo.md"])
    }

    @Test func aRemotePathIsNotAbbreviatedWithThisMacsHome() {
        let segments = LeoJumpBar.segments(
            path: "/Users/me/a.txt", host: .remote("hera"), workspaceRoot: nil, enclosing: [], home: "/Users/me")
        #expect(texts(segments) == ["Users", "me", "a.txt"])
    }

    @Test func enclosingSymbolsFollowTheFile() {
        let segments = LeoJumpBar.segments(
            path: "/r/a.swift", host: .local, workspaceRoot: "/r", enclosing: ["Outer", "method"])
        #expect(texts(segments) == ["a.swift", "Outer", "method"])
        #expect(segments.map(\.kind) == [.file, .symbol, .symbol])
    }

    @Test func namesFromTheHostAreSanitized() {
        let segments = LeoJumpBar.segments(
            path: "/r/in\u{202E}box\n/x.txt", host: .local, workspaceRoot: "/r", enclosing: ["a\u{0}b"])
        for text in texts(segments) {
            #expect(text.rangeOfCharacter(from: .controlCharacters) == nil)
            #expect(!text.contains("\u{202E}"))
        }
    }

    @Test func outlineGroupsByKindInAFixedOrderKeepingSourceOrder() {
        let sections = LeoJumpBar.outline([
            .init(name: "free", kind: "function", line: 9),
            .init(name: "Outer", kind: "class", line: 0),
            .init(name: "count", kind: "property", line: 1),
            .init(name: "method", kind: "method", line: 2),
            .init(name: "Inner", kind: "class", line: 4),
            .init(name: "odd", kind: "macro", line: 12),
        ])
        #expect(sections.map(\.title) == ["Types", "Functions", "Methods", "Properties", "Macro"])
        #expect(sections[0].entries.map(\.name) == ["Outer", "Inner"])
    }

    @Test func noSymbolsMeansNoSections() {
        #expect(LeoJumpBar.outline([]).isEmpty)
    }
}
