import Testing

@testable import LeoKit

@Suite("LeoSymbolKind")
struct LeoSymbolKindTests {
    @Test("every capture kind has a badge and a group title",
          arguments: [
              ("class", "C", "Types"), ("struct", "S", "Types"), ("enum", "E", "Types"),
              ("interface", "P", "Types"), ("extension", "X", "Types"), ("type", "T", "Types"),
              ("method", "M", "Methods"), ("function", "F", "Functions"),
              ("property", "V", "Properties"), ("constant", "K", "Constants"),
          ])
    func badgesAndGroups(captureKind: String, badge: String, group: String) {
        let kind = LeoSymbolKind.from(captureKind: captureKind)
        #expect(kind.badge == badge)
        #expect(kind.groupTitle == group)
    }

    @Test("an unknown capture kind keeps its own name as the group and a ? badge")
    func unknownKind() {
        let kind = LeoSymbolKind.from(captureKind: "macro")
        #expect(kind.groupTitle == "Macro")
        #expect(kind.badge == "?")
        #expect(kind != .method)
    }

    @Test("the jump bar outline groups Types before Functions, Methods, Properties and Constants")
    func groupOrder() {
        let sections = LeoJumpBar.outline([
            .init(name: "K", kind: "constant", line: 0),
            .init(name: "p", kind: "property", line: 1),
            .init(name: "m", kind: "method", line: 2),
            .init(name: "f", kind: "function", line: 3),
            .init(name: "S", kind: "struct", line: 4),
            .init(name: "E", kind: "enum", line: 5),
        ])
        #expect(sections.map(\.title) == ["Types", "Functions", "Methods", "Properties", "Constants"])
        #expect(sections[0].entries.map(\.name) == ["S", "E"])
    }
}
