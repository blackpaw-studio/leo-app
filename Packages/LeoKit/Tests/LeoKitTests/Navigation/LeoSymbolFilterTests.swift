import Foundation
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

    private func title(_ name: String, signature: String, in range: NSRange?) throws -> (title: String, indices: [Int]) {
        let entry = LeoJumpBar.OutlineEntry(name: name, kind: "function", line: 0, signature: signature, nameInSignature: range)
        let item = try #require(LeoSymbolFilter.sections([entry], query: name).first?.items.first)
        return (item.title, item.nameIndices)
    }

    @Test func aGoReceiverMethodStartsAtItsNameNotAtTheTypeThatContainsIt() throws {
        let signature = "func (r *Reader) Read(p []byte) {"

        let placed = try title("Read", signature: signature, in: NSRange(location: 17, length: 4))
        #expect(placed.title == "Read(p []byte)")
        #expect(placed.indices == [0, 1, 2, 3])

        let guessed = try title("Read", signature: signature, in: nil)
        #expect(guessed.title == "Read(p []byte)", "without the range, the first whole-identifier match")
    }

    @Test func aReceiverTypeNamedLikeTheMethodStillTitlesFromTheMethod() throws {
        let placed = try title("Read", signature: "func (r *Read) Read() {", in: NSRange(location: 15, length: 4))

        #expect(placed.title == "Read()")
    }

    @Test func aPythonDefStartsAtTheNameNotAtTheLetterInDef() throws {
        let placed = try title("f", signature: "def f():", in: NSRange(location: 4, length: 1))
        #expect(placed.title == "f()")
        #expect(placed.indices == [0])

        #expect(try title("f", signature: "def f():", in: nil).title == "f()", "the fallback skips the f inside def")
    }

    @Test func oneLineEmptyBodiesAreDropped() throws {
        #expect(try title("init", signature: "init() {}", in: NSRange(location: 0, length: 4)).title == "init()")
        let present = "func present(_ tabs: LeoEditorTabs) {}"
        #expect(try title("present", signature: present, in: NSRange(location: 5, length: 7)).title == "present(_ tabs: LeoEditorTabs)")
        // JavaScript shares the path: a one-line method body goes too.
        #expect(try title("open", signature: "open(a) { return a }", in: NSRange(location: 0, length: 4)).title == "open(a)")
        // Braces inside the parameter list are not the body.
        #expect(try title("f", signature: "func f(_ g: () -> Void = {}) {}", in: NSRange(location: 5, length: 1)).title == "f(_ g: () -> Void = {})")
    }

    @Test func onlyATrailingBodyIsCut() throws {
        func label(_ name: String, _ signature: String) throws -> String {
            // The name follows the keyword (`function f`, `func f`, `let open`, `init`, `struct S`).
            let keyword = signature.split(separator: " ").first.map(String.init) ?? ""
            let at = name == keyword ? 0 : keyword.utf16.count + 1
            return try title(name, signature: signature, in: NSRange(location: at, length: name.utf16.count)).title
        }
        #expect(try label("f", "function f<T extends { id: string }>(x: T) {") == "f<T extends { id: string }>(x: T)")
        #expect(try label("f", "func f() interface{} {") == "f() interface{}")
        #expect(try label("open", #"let open = "{""#) == #"open = "{""#)
        #expect(try label("init", "init() {}") == "init()")
        #expect(try label("S", "struct S { var x = 0 }") == "S")
    }

    @Test func aOneLetterSwiftNameSkipsTheLettersOfTheKeyword() throws {
        #expect(try title("c", signature: "func c() {}", in: NSRange(location: 5, length: 1)).title == "c()")
        #expect(try title("e", signature: "let e = 1", in: NSRange(location: 4, length: 1)).title == "e = 1")
        #expect(try title("c", signature: "func c() {}", in: nil).title == "c()")
        #expect(try title("e", signature: "let e = 1", in: nil).title == "e = 1")
    }

    @Test func aRangeThatDoesNotFitTheSignatureIsIgnored() throws {
        #expect(try title("go", signature: "func go() {", in: NSRange(location: 50, length: 2)).title == "go()")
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
