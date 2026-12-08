import Testing

@testable import LeoKit

struct LeoSymbolFilterTests {
    private func entry(
        _ name: String, _ kind: String, line: Int = 0, container: String? = nil, signature: String = ""
    ) -> LeoJumpBar.OutlineEntry {
        .init(name: name, kind: kind, line: line, container: container, signature: signature)
    }

    private static let entries: [LeoJumpBar.OutlineEntry] = [
        .init(name: "closed", kind: "property", line: 8, container: "Tabs", signature: "var closed = ClosedStack()"),
        .init(name: "close", kind: "method", line: 32, container: "Tabs", signature: "func close(_ id: Tab.ID) {"),
        .init(name: "Tabs", kind: "class", line: 3, signature: "final class Tabs {"),
        .init(name: "reopenClosedTab", kind: "method", line: 42, container: "Tabs", signature: "func reopenClosedTab() -> Bool {"),
        .init(name: "free", kind: "function", line: 90, signature: "func free() {}"),
    ]

    @Test func emptyQueryGroupsByKindInFixedOrderKeepingSourceOrder() {
        let sections = LeoSymbolFilter.sections(Self.entries, query: "")

        #expect(sections.map(\.title) == ["Types", "Functions", "Methods", "Properties"])
        #expect(sections[2].items.map(\.entry.name) == ["close", "reopenClosedTab"])
    }

    @Test func queryKeepsOnlyMatchesAndRanksBestFirstWithinAGroup() {
        let sections = LeoSymbolFilter.sections(Self.entries, query: "clo")

        #expect(sections.map(\.title) == ["Methods", "Properties"])
        #expect(sections[0].items.map(\.entry.name) == ["close", "reopenClosedTab"], "a name prefix outranks a hump match")
        #expect(sections[1].items.map(\.entry.name) == ["closed"])
    }

    @Test func titleStartsAtTheNameAndDropsTheOpeningBrace() throws {
        let sections = LeoSymbolFilter.sections(Self.entries, query: "close")
        let close = try #require(sections.first { $0.title == "Methods" }?.items.first)

        #expect(close.title == "close(_ id: Tab.ID)")
        #expect(close.nameIndices == [0, 1, 2, 3, 4])
    }

    @Test func aPythonDeclarationLosesItsTrailingColon() throws {
        let item = try #require(LeoSymbolFilter.sections(
            [entry("push", "function", container: "Stack", signature: "def push(self, tab):")], query: "").first?.items.first)

        #expect(item.title == "push(self, tab)")
    }

    @Test func matchIndicesLandInTheTitleWhenTheNameIsNotFirst() throws {
        let item = try #require(LeoSymbolFilter.sections([entry("go", "function", signature: "async func go() {")], query: "go")
            .first?.items.first)

        #expect(item.title == "go()")
        #expect(item.nameIndices == [0, 1])
    }

    @Test func aSymbolWithoutASignatureShowsItsName() throws {
        let item = try #require(LeoSymbolFilter.sections([entry("bare", "function")], query: "").first?.items.first)

        #expect(item.title == "bare")
        #expect(item.nameIndices.isEmpty)
    }

    @Test func noMatchLeavesNoSections() {
        #expect(LeoSymbolFilter.sections(Self.entries, query: "zzz").isEmpty)
    }

    @Test func duplicateNamesStayDistinct() {
        let twins = [entry("Outer", "struct", line: 1), entry("Outer", "extension", line: 9)]

        let items = LeoSymbolFilter.sections(twins, query: "Outer").flatMap(\.items)

        #expect(items.map(\.entry.line) == [1, 9])
    }

    @Test func unknownKindsGetTheirOwnGroupAfterTheKnownOnes() {
        let sections = LeoSymbolFilter.sections([entry("a", "macro"), entry("b", "function")], query: "")

        #expect(sections.map(\.title) == ["Functions", "Macro"])
    }
}
