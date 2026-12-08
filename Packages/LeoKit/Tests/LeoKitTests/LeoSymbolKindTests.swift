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

    @Test("a function directly inside a type is a method", arguments: ["class", "struct", "enum", "interface", "extension"])
    func functionInATypeIsAMethod(container: String) {
        let kind = LeoSymbolKind.from(captureKind: "function", containerKind: container)
        #expect(kind == .method)
        #expect(kind.badge == "M")
        #expect(kind.groupTitle == "Methods")
    }

    @Test("a function nested in a function, or on its own, stays a function")
    func functionElsewhereStaysAFunction() {
        #expect(LeoSymbolKind.from(captureKind: "function", containerKind: "function") == .function)
        #expect(LeoSymbolKind.from(captureKind: "function", containerKind: "method") == .function)
        #expect(LeoSymbolKind.from(captureKind: "function", containerKind: nil) == .function)
    }

    @Test("only a function changes with its container")
    func otherKindsKeepTheirOwn() {
        #expect(LeoSymbolKind.from(captureKind: "class", containerKind: "class") == .classType)
        #expect(LeoSymbolKind.from(captureKind: "property", containerKind: "class") == .property)
        #expect(LeoSymbolKind.from(captureKind: "method", containerKind: "class") == .method)
    }

    @Test("the outline lists a Python method under Methods and its nested def under Functions")
    func outlineGroupsMethodsByContainer() {
        let sections = LeoJumpBar.outline([
            .init(name: "A", kind: "class", line: 0),
            .init(name: "m", kind: "function", line: 1, container: "A", containerKind: "class"),
            .init(name: "inner", kind: "function", line: 2, container: "m", containerKind: "function"),
            .init(name: "free", kind: "function", line: 4),
        ])
        #expect(sections.map(\.title) == ["Types", "Functions", "Methods"])
        #expect(sections[1].entries.map(\.name) == ["inner", "free"])
        #expect(sections[2].entries.map(\.name) == ["m"])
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
